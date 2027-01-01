"""Domain transport, sleeper, rate-limiter, and upload-source protocols."""

from __future__ import annotations

from collections.abc import Callable, Mapping
from dataclasses import dataclass
from typing import IO, Protocol, runtime_checkable


@dataclass(frozen=True, slots=True)
class HttpResponse:
    """Normalized low-level HTTP response passed between transport and services."""

    status_code: int
    body: str
    retry_after: float | None = None


@dataclass(frozen=True, slots=True)
class MultipartUploadRequest:
    """Streaming multipart upload request targeting DoodStream's dynamic CDN upload server."""

    absolute_url: str
    fields: Mapping[str, str]
    filename: str
    content_type: str
    open_stream: Callable[[], IO[bytes]]
    is_replayable: bool
    close_stream: bool = True


Sleeper = Callable[[float], None]
AsyncSleeper = Callable[[float], object]
RandomFn = Callable[[], float]


@runtime_checkable
class RateLimiter(Protocol):
    """Optional client-side synchronous rate-limiter hook (disabled by default)."""

    def acquire(self) -> None: ...


@runtime_checkable
class AsyncRateLimiter(Protocol):
    """Optional client-side asynchronous rate-limiter hook (disabled by default)."""

    async def acquire(self) -> None: ...


class HttpTransport(Protocol):
    """Synchronous HTTP transport port implemented by infrastructure adapters."""

    def get(
        self,
        path: str,
        query: Mapping[str, str | None],
        *,
        is_idempotent: bool,
    ) -> HttpResponse: ...

    def post_multipart(self, request: MultipartUploadRequest) -> HttpResponse: ...

    def close(self) -> None: ...


class AsyncHttpTransport(Protocol):
    """Asynchronous HTTP transport port implemented by infrastructure adapters."""

    async def get(
        self,
        path: str,
        query: Mapping[str, str | None],
        *,
        is_idempotent: bool,
    ) -> HttpResponse: ...

    async def post_multipart(self, request: MultipartUploadRequest) -> HttpResponse: ...

    async def aclose(self) -> None: ...
