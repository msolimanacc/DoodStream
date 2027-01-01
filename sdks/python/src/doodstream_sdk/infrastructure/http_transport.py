"""Shared HTTP helpers, streaming RFC 7578 multipart encoders, and httpx adapters."""

from __future__ import annotations

import asyncio
import math
import uuid
from collections.abc import AsyncIterator, Iterator, Mapping
from datetime import datetime, timezone
from email.utils import parsedate_to_datetime
from urllib.parse import quote, urlencode

import httpx

from ..domain.config import DoodStreamConfig
from ..domain.errors import NetworkError
from ..domain.ports import HttpResponse, MultipartUploadRequest
from .redact import redact_api_key

UPLOAD_CHUNK_SIZE = 65536


def build_api_url(
    base_url: str,
    path: str,
    api_key: str,
    query: Mapping[str, str | None],
) -> str:
    """Builds a strictly percent-encoded API GET URL with `key={api_key}`."""
    normalized_path = path.lstrip("/")
    params: list[tuple[str, str]] = [("key", api_key)]
    for key, value in query.items():
        if value is not None:
            params.append((key, value))
    return f"{base_url}/{normalized_path}?{urlencode(params, quote_via=quote)}"


def build_upload_url(absolute_url: str, api_key: str) -> str:
    """Appends bare `?{api_key}` to the dynamic upload server URL."""
    separator = "&" if "?" in absolute_url else "?"
    return f"{absolute_url}{separator}{quote(api_key, safe='')}"


def parse_retry_after(header_value: str | None) -> float | None:
    """Parses `Retry-After` as delta-seconds or HTTP-date into non-negative seconds."""
    if not header_value:
        return None
    trimmed = header_value.strip()
    if not trimmed:
        return None
    try:
        seconds = float(trimmed)
        return max(0.0, seconds) if math.isfinite(seconds) else None
    except ValueError:
        pass
    try:
        dt = parsedate_to_datetime(trimmed)
    except (TypeError, ValueError):
        return None
    if dt.tzinfo is None:
        dt = dt.replace(tzinfo=timezone.utc)
    delta = (dt - datetime.now(timezone.utc)).total_seconds()
    return max(0.0, delta)


def _escape_disposition_value(value: str) -> str:
    return value.replace("\r", "").replace("\n", "").replace("\\", "\\\\").replace('"', '\\"')


def _build_multipart_headers(
    boundary: str,
    fields: Mapping[str, str],
    filename: str,
    content_type: str,
) -> tuple[bytes, bytes]:
    parts: list[bytes] = []
    for name, value in fields.items():
        safe_name = _escape_disposition_value(name)
        parts.append(
            f"--{boundary}\r\n"
            f'Content-Disposition: form-data; name="{safe_name}"\r\n'
            f"\r\n"
            f"{value}\r\n".encode("utf-8")
        )
    safe_filename = _escape_disposition_value(filename)
    safe_ctype = content_type.replace("\r", "").replace("\n", "") or "application/octet-stream"
    parts.append(
        f"--{boundary}\r\n"
        f'Content-Disposition: form-data; name="file"; filename="{safe_filename}"\r\n'
        f"Content-Type: {safe_ctype}\r\n"
        f"\r\n".encode("utf-8")
    )
    prefix = b"".join(parts)
    suffix = f"\r\n--{boundary}--\r\n".encode("utf-8")
    return prefix, suffix


def _iter_multipart_chunks(
    request: MultipartUploadRequest,
    boundary: str,
) -> Iterator[bytes]:
    prefix, suffix = _build_multipart_headers(
        boundary, request.fields, request.filename, request.content_type
    )
    yield prefix
    stream = request.open_stream()
    try:
        while True:
            chunk = stream.read(UPLOAD_CHUNK_SIZE)
            if not chunk:
                break
            yield chunk
    finally:
        if request.close_stream:
            stream.close()
    yield suffix


class _SyncMultipartStream(httpx.SyncByteStream):
    def __init__(self, request: MultipartUploadRequest, boundary: str) -> None:
        self._request = request
        self._boundary = boundary

    def __iter__(self) -> Iterator[bytes]:
        return _iter_multipart_chunks(self._request, self._boundary)


class _AsyncMultipartStream(httpx.AsyncByteStream):
    def __init__(self, request: MultipartUploadRequest, boundary: str) -> None:
        self._request = request
        self._boundary = boundary

    async def __aiter__(self) -> AsyncIterator[bytes]:
        prefix, suffix = _build_multipart_headers(
            self._boundary,
            self._request.fields,
            self._request.filename,
            self._request.content_type,
        )
        yield prefix
        stream = await asyncio.to_thread(self._request.open_stream)
        try:
            while True:
                chunk = await asyncio.to_thread(stream.read, UPLOAD_CHUNK_SIZE)
                if not chunk:
                    break
                yield chunk
        finally:
            if self._request.close_stream:
                await asyncio.to_thread(stream.close)
        yield suffix


def _build_default_headers(config: DoodStreamConfig) -> dict[str, str]:
    headers: dict[str, str] = {"Accept": "application/json"}
    if config.user_agent:
        headers["User-Agent"] = config.user_agent
    return headers


def _to_http_response(response: httpx.Response) -> HttpResponse:
    return HttpResponse(
        status_code=response.status_code,
        body=response.text,
        retry_after=parse_retry_after(response.headers.get("retry-after")),
    )


def _raise_network_error(exc: httpx.HTTPError, api_key: str) -> None:
    is_timeout = isinstance(exc, httpx.TimeoutException)
    safe_msg = redact_api_key(str(exc), api_key)
    label = "timeout" if is_timeout else "network error"
    raise NetworkError(
        f"DoodStream {label}: {safe_msg}",
        is_timeout=is_timeout,
    ) from None


class HttpxTransport:
    """Synchronous `httpx.Client` adapter implementing `HttpTransport`."""

    def __init__(
        self,
        config: DoodStreamConfig,
        *,
        transport: httpx.BaseTransport | None = None,
        client: httpx.Client | None = None,
    ) -> None:
        self._config = config
        self._owns_client = client is None
        self._client = client or httpx.Client(
            transport=transport,
            timeout=config.timeout,
            headers=_build_default_headers(config),
        )

    def get(
        self,
        path: str,
        query: Mapping[str, str | None],
        *,
        is_idempotent: bool,
    ) -> HttpResponse:
        del is_idempotent
        url = build_api_url(self._config.base_url, path, self._config.api_key, query)
        try:
            response = self._client.get(url, timeout=self._config.timeout)
        except httpx.HTTPError as exc:
            _raise_network_error(exc, self._config.api_key)
        return _to_http_response(response)

    def post_multipart(self, request: MultipartUploadRequest) -> HttpResponse:
        url = build_upload_url(request.absolute_url, self._config.api_key)
        boundary = f"----DoodStreamBoundary{uuid.uuid4().hex}"
        headers = {"Content-Type": f"multipart/form-data; boundary={boundary}"}
        stream = _SyncMultipartStream(request, boundary)
        try:
            response = self._client.post(
                url,
                headers=headers,
                content=stream,
                timeout=self._config.upload_timeout,
            )
        except httpx.HTTPError as exc:
            _raise_network_error(exc, self._config.api_key)
        return _to_http_response(response)

    def close(self) -> None:
        if self._owns_client:
            self._client.close()


class AsyncHttpxTransport:
    """Asynchronous `httpx.AsyncClient` adapter implementing `AsyncHttpTransport`."""

    def __init__(
        self,
        config: DoodStreamConfig,
        *,
        transport: httpx.AsyncBaseTransport | None = None,
        client: httpx.AsyncClient | None = None,
    ) -> None:
        self._config = config
        self._owns_client = client is None
        self._client = client or httpx.AsyncClient(
            transport=transport,
            timeout=config.timeout,
            headers=_build_default_headers(config),
        )

    async def get(
        self,
        path: str,
        query: Mapping[str, str | None],
        *,
        is_idempotent: bool,
    ) -> HttpResponse:
        del is_idempotent
        url = build_api_url(self._config.base_url, path, self._config.api_key, query)
        try:
            response = await self._client.get(url, timeout=self._config.timeout)
        except httpx.HTTPError as exc:
            _raise_network_error(exc, self._config.api_key)
        return _to_http_response(response)

    async def post_multipart(self, request: MultipartUploadRequest) -> HttpResponse:
        url = build_upload_url(request.absolute_url, self._config.api_key)
        boundary = f"----DoodStreamBoundary{uuid.uuid4().hex}"
        headers = {"Content-Type": f"multipart/form-data; boundary={boundary}"}
        stream = _AsyncMultipartStream(request, boundary)
        try:
            response = await self._client.post(
                url,
                headers=headers,
                content=stream,
                timeout=self._config.upload_timeout,
            )
        except httpx.HTTPError as exc:
            _raise_network_error(exc, self._config.api_key)
        return _to_http_response(response)

    async def aclose(self) -> None:
        if self._owns_client:
            await self._client.aclose()
