"""Streaming upload and file-clone service (sync and async)."""

from __future__ import annotations

from collections.abc import Callable
from pathlib import Path
from typing import IO

from ..domain.errors import ValidationError
from ..domain.models import ClonedFile, UploadedFile, UploadServer
from ..domain.ports import AsyncHttpTransport, HttpTransport, MultipartUploadRequest
from ..infrastructure.parsers import (
    parse_cloned_file,
    parse_envelope,
    parse_upload_server,
    parse_uploaded_files,
)
from .validation import require_http_url, require_non_empty


def _build_clone_query(file_code: str, folder_id: str | None) -> dict[str, str | None]:
    return {
        "file_code": require_non_empty(file_code, "file_code"),
        "fld_id": folder_id.strip() if folder_id and folder_id.strip() else None,
    }


def _build_upload_request(
    upload_server_url: str,
    api_key: str,
    *,
    file_path: str | Path | None,
    file_obj: IO[bytes] | None,
    stream_factory: Callable[[], IO[bytes]] | None,
    filename: str | None,
    content_type: str,
    folder_id: str | None,
) -> MultipartUploadRequest:
    validated_url = require_http_url(upload_server_url, "upload_server_url")
    return _prepare_upload_source(
        validated_url,
        api_key,
        file_path=file_path,
        file_obj=file_obj,
        stream_factory=stream_factory,
        filename=filename,
        content_type=content_type,
        folder_id=folder_id,
    )


def _prepare_upload_source(
    validated_url: str | None,
    api_key: str,
    *,
    file_path: str | Path | None,
    file_obj: IO[bytes] | None,
    stream_factory: Callable[[], IO[bytes]] | None,
    filename: str | None,
    content_type: str,
    folder_id: str | None,
) -> MultipartUploadRequest:
    sources = sum(s is not None for s in (file_path, file_obj, stream_factory))
    if sources != 1:
        raise ValidationError(
            "Provide exactly one upload source: file_path, file_obj, or stream_factory."
        )

    fields: dict[str, str] = {"api_key": api_key}
    if folder_id is not None and folder_id.strip():
        fields["fld_id"] = folder_id.strip()

    if file_path is not None:
        raw_str = str(file_path)
        if not raw_str.strip():
            raise ValidationError("file_path cannot be empty or whitespace.")
        resolved_path = Path(file_path)
        if not resolved_path.is_file():
            raise FileNotFoundError(f"Upload file not found: {resolved_path}")
        resolved_name = (
            filename.strip() if filename and filename.strip() else resolved_path.name
        )
        return MultipartUploadRequest(
            absolute_url=validated_url or "",
            fields=fields,
            filename=resolved_name,
            content_type=content_type,
            open_stream=lambda p=resolved_path: p.open("rb"),
            is_replayable=True,
            close_stream=True,
        )

    if stream_factory is not None:
        resolved_name = require_non_empty(filename, "filename")
        return MultipartUploadRequest(
            absolute_url=validated_url or "",
            fields=fields,
            filename=resolved_name,
            content_type=content_type,
            open_stream=stream_factory,
            is_replayable=True,
            close_stream=True,
        )

    assert file_obj is not None
    derived_name = filename
    if not derived_name or not derived_name.strip():
        obj_name = getattr(file_obj, "name", None)
        if isinstance(obj_name, str) and obj_name.strip():
            derived_name = Path(obj_name).name
    resolved_name = require_non_empty(derived_name, "filename")
    return MultipartUploadRequest(
        absolute_url=validated_url or "",
        fields=fields,
        filename=resolved_name,
        content_type=content_type,
        open_stream=lambda s=file_obj: s,
        is_replayable=False,
        close_stream=False,
    )


def _with_server_url(request: MultipartUploadRequest, url: str) -> MultipartUploadRequest:
    return MultipartUploadRequest(
        absolute_url=url,
        fields=request.fields,
        filename=request.filename,
        content_type=request.content_type,
        open_stream=request.open_stream,
        is_replayable=request.is_replayable,
        close_stream=request.close_stream,
    )


class UploadService:
    """Synchronous streaming upload and clone operations."""

    def __init__(self, transport: HttpTransport, api_key: str) -> None:
        self._transport = transport
        self._api_key = api_key

    def get_upload_server(self) -> UploadServer:
        response = self._transport.get("upload/server", {}, is_idempotent=True)
        envelope, _ = parse_envelope(response, api_key=self._api_key)
        return parse_upload_server(envelope)

    def upload_to_server(
        self,
        upload_server_url: str,
        file_path: str | Path | None = None,
        *,
        file_obj: IO[bytes] | None = None,
        stream_factory: Callable[[], IO[bytes]] | None = None,
        filename: str | None = None,
        content_type: str = "application/octet-stream",
        folder_id: str | None = None,
    ) -> list[UploadedFile]:
        request = _build_upload_request(
            upload_server_url,
            self._api_key,
            file_path=file_path,
            file_obj=file_obj,
            stream_factory=stream_factory,
            filename=filename,
            content_type=content_type,
            folder_id=folder_id,
        )
        response = self._transport.post_multipart(request)
        envelope, _ = parse_envelope(response, api_key=self._api_key)
        return parse_uploaded_files(envelope)

    def upload_file(
        self,
        file_path: str | Path | None = None,
        *,
        file_obj: IO[bytes] | None = None,
        stream_factory: Callable[[], IO[bytes]] | None = None,
        filename: str | None = None,
        content_type: str = "application/octet-stream",
        folder_id: str | None = None,
    ) -> list[UploadedFile]:
        # Validate upload source BEFORE calling GET /upload/server
        prepared = _prepare_upload_source(
            None,
            self._api_key,
            file_path=file_path,
            file_obj=file_obj,
            stream_factory=stream_factory,
            filename=filename,
            content_type=content_type,
            folder_id=folder_id,
        )
        server = self.get_upload_server()
        request = _with_server_url(prepared, server.url)
        response = self._transport.post_multipart(request)
        envelope, _ = parse_envelope(response, api_key=self._api_key)
        return parse_uploaded_files(envelope)

    def clone_file(self, file_code: str, folder_id: str | None = None) -> ClonedFile:
        query = _build_clone_query(file_code, folder_id)
        response = self._transport.get("file/clone", query, is_idempotent=False)
        envelope, _ = parse_envelope(response, api_key=self._api_key)
        return parse_cloned_file(envelope)


class AsyncUploadService:
    """Asynchronous streaming upload and clone operations."""

    def __init__(self, transport: AsyncHttpTransport, api_key: str) -> None:
        self._transport = transport
        self._api_key = api_key

    async def get_upload_server(self) -> UploadServer:
        response = await self._transport.get("upload/server", {}, is_idempotent=True)
        envelope, _ = parse_envelope(response, api_key=self._api_key)
        return parse_upload_server(envelope)

    async def upload_to_server(
        self,
        upload_server_url: str,
        file_path: str | Path | None = None,
        *,
        file_obj: IO[bytes] | None = None,
        stream_factory: Callable[[], IO[bytes]] | None = None,
        filename: str | None = None,
        content_type: str = "application/octet-stream",
        folder_id: str | None = None,
    ) -> list[UploadedFile]:
        request = _build_upload_request(
            upload_server_url,
            self._api_key,
            file_path=file_path,
            file_obj=file_obj,
            stream_factory=stream_factory,
            filename=filename,
            content_type=content_type,
            folder_id=folder_id,
        )
        response = await self._transport.post_multipart(request)
        envelope, _ = parse_envelope(response, api_key=self._api_key)
        return parse_uploaded_files(envelope)

    async def upload_file(
        self,
        file_path: str | Path | None = None,
        *,
        file_obj: IO[bytes] | None = None,
        stream_factory: Callable[[], IO[bytes]] | None = None,
        filename: str | None = None,
        content_type: str = "application/octet-stream",
        folder_id: str | None = None,
    ) -> list[UploadedFile]:
        prepared = _prepare_upload_source(
            None,
            self._api_key,
            file_path=file_path,
            file_obj=file_obj,
            stream_factory=stream_factory,
            filename=filename,
            content_type=content_type,
            folder_id=folder_id,
        )
        server = await self.get_upload_server()
        request = _with_server_url(prepared, server.url)
        response = await self._transport.post_multipart(request)
        envelope, _ = parse_envelope(response, api_key=self._api_key)
        return parse_uploaded_files(envelope)

    async def clone_file(self, file_code: str, folder_id: str | None = None) -> ClonedFile:
        query = _build_clone_query(file_code, folder_id)
        response = await self._transport.get("file/clone", query, is_idempotent=False)
        envelope, _ = parse_envelope(response, api_key=self._api_key)
        return parse_cloned_file(envelope)
