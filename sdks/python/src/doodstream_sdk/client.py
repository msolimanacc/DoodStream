"""Synchronous composition root for the DoodStream Python SDK."""

from __future__ import annotations

from types import TracebackType

import httpx

from .application import (
    AccountService,
    ExtrasService,
    FilesService,
    FoldersService,
    RemoteUploadService,
    UploadService,
)
from .domain.config import DoodStreamConfig
from .domain.errors import AuthenticationError
from .domain.ports import RandomFn, Sleeper
from .infrastructure.http_transport import HttpxTransport
from .infrastructure.retry_transport import RetryingHttpTransport


class DoodStreamClient:
    """Synchronous DoodStream API client with context-manager lifecycle support."""

    def __init__(
        self,
        config: DoodStreamConfig | None = None,
        *,
        api_key: str | None = None,
        transport: httpx.BaseTransport | None = None,
        http_client: httpx.Client | None = None,
        sleeper: Sleeper | None = None,
        random_fn: RandomFn | None = None,
    ) -> None:
        if config is None:
            if api_key is None:
                raise AuthenticationError("Either config or api_key must be provided.")
            config = DoodStreamConfig(api_key=api_key)
        self._config = config

        base_transport = HttpxTransport(config, transport=transport, client=http_client)
        self._transport = RetryingHttpTransport(
            base_transport,
            config.retry_policy,
            sleeper=sleeper,
            random_fn=random_fn,
            rate_limiter=config.rate_limiter,
        )

        self._account = AccountService(self._transport, config.api_key)
        self._upload = UploadService(self._transport, config.api_key)
        self._remote_upload = RemoteUploadService(self._transport, config.api_key)
        self._folders = FoldersService(self._transport, config.api_key)
        self._files = FilesService(self._transport, config.api_key)
        self._extras = ExtrasService(config.embed_base_url)

    @property
    def config(self) -> DoodStreamConfig:
        return self._config

    @property
    def account(self) -> AccountService:
        return self._account

    @property
    def upload(self) -> UploadService:
        return self._upload

    @property
    def remote_upload(self) -> RemoteUploadService:
        return self._remote_upload

    @property
    def folders(self) -> FoldersService:
        return self._folders

    @property
    def files(self) -> FilesService:
        return self._files

    @property
    def extras(self) -> ExtrasService:
        return self._extras

    def close(self) -> None:
        self._transport.close()

    def __enter__(self) -> DoodStreamClient:
        return self

    def __exit__(
        self,
        exc_type: type[BaseException] | None,
        exc_val: BaseException | None,
        exc_tb: TracebackType | None,
    ) -> None:
        self.close()

    def __repr__(self) -> str:
        return f"DoodStreamClient(config={self._config!r})"
