"""Remote URL upload API service (sync and async)."""

from __future__ import annotations

from ..domain.errors import ValidationError
from ..domain.models import (
    RemoteUploadActionOptions,
    RemoteUploadActionResult,
    RemoteUploadAdded,
    RemoteUploadItem,
    RemoteUploadSlots,
)
from ..domain.ports import AsyncHttpTransport, HttpTransport
from ..infrastructure.parsers import (
    parse_envelope,
    parse_remote_upload_action_result,
    parse_remote_upload_added,
    parse_remote_upload_items,
    parse_remote_upload_slots,
)
from .validation import require_http_url, require_non_empty


def _build_add_query(
    url: str,
    folder_id: str | None,
    new_title: str | None,
) -> dict[str, str | None]:
    return {
        "url": require_http_url(url, "url"),
        "fld_id": folder_id.strip() if folder_id and folder_id.strip() else None,
        "new_title": new_title.strip() if new_title and new_title.strip() else None,
    }


def _build_actions_query(
    options: RemoteUploadActionOptions | None,
    *,
    restart_errors: bool,
    clear_errors: bool,
    clear_all: bool,
    delete_code: str | None,
) -> dict[str, str | None]:
    resolved = options or RemoteUploadActionOptions(
        restart_errors=restart_errors,
        clear_errors=clear_errors,
        clear_all=clear_all,
        delete_code=delete_code,
    )
    query: dict[str, str | None] = {}
    if resolved.restart_errors:
        query["restart_errors"] = "1"
    if resolved.clear_errors:
        query["clear_errors"] = "1"
    if resolved.clear_all:
        query["clear_all"] = "1"
    if resolved.delete_code is not None:
        query["delete_code"] = require_non_empty(resolved.delete_code, "delete_code")
    if not query:
        raise ValidationError(
            "At least one remote upload action must be specified "
            "(restart_errors, clear_errors, clear_all, or delete_code)."
        )
    return query


class RemoteUploadService:
    """Synchronous DoodStream Remote Upload operations."""

    def __init__(self, transport: HttpTransport, api_key: str) -> None:
        self._transport = transport
        self._api_key = api_key

    def add(
        self,
        url: str,
        folder_id: str | None = None,
        new_title: str | None = None,
    ) -> RemoteUploadAdded:
        query = _build_add_query(url, folder_id, new_title)
        response = self._transport.get("upload/url", query, is_idempotent=False)
        envelope, _ = parse_envelope(response, api_key=self._api_key)
        return parse_remote_upload_added(envelope)

    def list(self) -> list[RemoteUploadItem]:
        response = self._transport.get("urlupload/list", {}, is_idempotent=True)
        envelope, _ = parse_envelope(response, api_key=self._api_key)
        return parse_remote_upload_items(envelope)

    def get_status(self, file_code: str) -> list[RemoteUploadItem]:
        query = {"file_code": require_non_empty(file_code, "file_code")}
        response = self._transport.get("urlupload/status", query, is_idempotent=True)
        envelope, _ = parse_envelope(response, api_key=self._api_key)
        return parse_remote_upload_items(envelope)

    def get_slots(self) -> RemoteUploadSlots:
        response = self._transport.get("urlupload/slots", {}, is_idempotent=True)
        envelope, _ = parse_envelope(response, api_key=self._api_key)
        return parse_remote_upload_slots(envelope)

    def perform_actions(
        self,
        options: RemoteUploadActionOptions | None = None,
        *,
        restart_errors: bool = False,
        clear_errors: bool = False,
        clear_all: bool = False,
        delete_code: str | None = None,
    ) -> RemoteUploadActionResult:
        query = _build_actions_query(
            options,
            restart_errors=restart_errors,
            clear_errors=clear_errors,
            clear_all=clear_all,
            delete_code=delete_code,
        )
        response = self._transport.get("urlupload/actions", query, is_idempotent=False)
        _, meta = parse_envelope(response, api_key=self._api_key)
        return parse_remote_upload_action_result(meta)

    def restart_errors(self) -> RemoteUploadActionResult:
        return self.perform_actions(restart_errors=True)

    def clear_errors(self) -> RemoteUploadActionResult:
        return self.perform_actions(clear_errors=True)

    def clear_all(self) -> RemoteUploadActionResult:
        return self.perform_actions(clear_all=True)

    def delete_transfer(self, file_code: str) -> RemoteUploadActionResult:
        return self.perform_actions(delete_code=file_code)


class AsyncRemoteUploadService:
    """Asynchronous DoodStream Remote Upload operations."""

    def __init__(self, transport: AsyncHttpTransport, api_key: str) -> None:
        self._transport = transport
        self._api_key = api_key

    async def add(
        self,
        url: str,
        folder_id: str | None = None,
        new_title: str | None = None,
    ) -> RemoteUploadAdded:
        query = _build_add_query(url, folder_id, new_title)
        response = await self._transport.get("upload/url", query, is_idempotent=False)
        envelope, _ = parse_envelope(response, api_key=self._api_key)
        return parse_remote_upload_added(envelope)

    async def list(self) -> list[RemoteUploadItem]:
        response = await self._transport.get("urlupload/list", {}, is_idempotent=True)
        envelope, _ = parse_envelope(response, api_key=self._api_key)
        return parse_remote_upload_items(envelope)

    async def get_status(self, file_code: str) -> list[RemoteUploadItem]:
        query = {"file_code": require_non_empty(file_code, "file_code")}
        response = await self._transport.get("urlupload/status", query, is_idempotent=True)
        envelope, _ = parse_envelope(response, api_key=self._api_key)
        return parse_remote_upload_items(envelope)

    async def get_slots(self) -> RemoteUploadSlots:
        response = await self._transport.get("urlupload/slots", {}, is_idempotent=True)
        envelope, _ = parse_envelope(response, api_key=self._api_key)
        return parse_remote_upload_slots(envelope)

    async def perform_actions(
        self,
        options: RemoteUploadActionOptions | None = None,
        *,
        restart_errors: bool = False,
        clear_errors: bool = False,
        clear_all: bool = False,
        delete_code: str | None = None,
    ) -> RemoteUploadActionResult:
        query = _build_actions_query(
            options,
            restart_errors=restart_errors,
            clear_errors=clear_errors,
            clear_all=clear_all,
            delete_code=delete_code,
        )
        response = await self._transport.get("urlupload/actions", query, is_idempotent=False)
        _, meta = parse_envelope(response, api_key=self._api_key)
        return parse_remote_upload_action_result(meta)

    async def restart_errors(self) -> RemoteUploadActionResult:
        return await self.perform_actions(restart_errors=True)

    async def clear_errors(self) -> RemoteUploadActionResult:
        return await self.perform_actions(clear_errors=True)

    async def clear_all(self) -> RemoteUploadActionResult:
        return await self.perform_actions(clear_all=True)

    async def delete_transfer(self, file_code: str) -> RemoteUploadActionResult:
        return await self.perform_actions(delete_code=file_code)
