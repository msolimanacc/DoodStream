"""Asynchronous composition root for the DoodStream Python SDK."""

from __future__ import annotations

from types import TracebackType

import httpx

from .application import (
    AsyncAccountService,
    AsyncFilesService,
    AsyncFoldersService,
    AsyncRemoteUploadService,
    AsyncUploadService,
    ExtrasService,
)
from .domain.config import DoodStreamConfig
from .domain.errors import AuthenticationError
from .domain.ports import AsyncSleeper, RandomFn
from .infrastructure.http_transport import AsyncHttpxTransport
from .infrastructure.retry_transport import AsyncRetryingHttpTransport


class AsyncDoodStreamClient:
    """Asynchronous DoodStream API client with async context-manager lifecycle support."""

    def __init__(
        self,
        config: DoodStreamConfig | None = None,
        *,
        api_key: str | None = None,
        transport: httpx.AsyncBaseTransport | None = None,
        http_client: httpx.AsyncClient | None = None,
        sleeper: AsyncSleeper | None = None,
        random_fn: RandomFn | None = None,
    ) -> None:
        if config is None:
            if api_key is None:
                raise AuthenticationError("Either config or api_key must be provided.")
            config = DoodStreamConfig(api_key=api_key)
        self._config = config

        base_transport = AsyncHttpxTransport(config, transport=transport, client=http_client)
        self._transport = AsyncRetryingHttpTransport(
            base_transport,
            config.retry_policy,
            sleeper=sleeper,
            random_fn=random_fn,
            rate_limiter=config.async_rate_limiter,
        )

        self._account = AsyncAccountService(self._transport, config.api_key)
        self._upload = AsyncUploadService(self._transport, config.api_key)
        self._remote_upload = AsyncRemoteUploadService(self._transport, config.api_key)
        self._folders = AsyncFoldersService(self._transport, config.api_key)
        self._files = AsyncFilesService(self._transport, config.api_key)
        self._extras = ExtrasService(config.embed_base_url)

    @property
    def config(self) -> DoodStreamConfig:
        return self._config

    @property
    def account(self) -> AsyncAccountService:
        return self._account

    @property
    def upload(self) -> AsyncUploadService:
        return self._upload

    @property
    def remote_upload(self) -> AsyncRemoteUploadService:
        return self._remote_upload

    @property
    def folders(self) -> AsyncFoldersService:
        return self._folders

    @property
    def files(self) -> AsyncFilesService:
        return self._files

    @property
    def extras(self) -> ExtrasService:
        return self._extras

    async def aclose(self) -> None:
        await self._transport.aclose()

    async def __aenter__(self) -> AsyncDoodStreamClient:
        return self

    async def __aexit__(
        self,
        exc_type: type[BaseException] | None,
        exc_val: BaseException | None,
        exc_tb: TracebackType | None,
    ) -> None:
        await self.aclose()

    def __repr__(self) -> str:
        return f"AsyncDoodStreamClient(config={self._config!r})"
