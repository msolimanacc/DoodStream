"""Folder management API service (sync and async)."""

from __future__ import annotations

from ..domain.models import CreatedFolder, FolderContents
from ..domain.ports import AsyncHttpTransport, HttpTransport
from ..infrastructure.parsers import (
    parse_bool_result,
    parse_created_folder,
    parse_envelope,
    parse_folder_contents,
)
from .validation import require_non_empty


def _build_create_query(name: str, parent_id: str | None) -> dict[str, str | None]:
    return {
        "name": require_non_empty(name, "name"),
        "parent_id": parent_id.strip() if parent_id and parent_id.strip() else None,
    }


def _build_rename_query(folder_id: str, name: str) -> dict[str, str | None]:
    return {
        "fld_id": require_non_empty(folder_id, "folder_id"),
        "name": require_non_empty(name, "name"),
    }


def _build_list_query(folder_id: str, only_folders: bool | None) -> dict[str, str | None]:
    return {
        "fld_id": require_non_empty(folder_id, "folder_id"),
        "only_folders": None if only_folders is None else ("1" if only_folders else "0"),
    }


class FoldersService:
    """Synchronous DoodStream Folder operations."""

    def __init__(self, transport: HttpTransport, api_key: str) -> None:
        self._transport = transport
        self._api_key = api_key

    def create(self, name: str, parent_id: str | None = None) -> CreatedFolder:
        query = _build_create_query(name, parent_id)
        response = self._transport.get("folder/create", query, is_idempotent=False)
        envelope, _ = parse_envelope(response, api_key=self._api_key)
        return parse_created_folder(envelope)

    def rename(self, folder_id: str, name: str) -> bool:
        query = _build_rename_query(folder_id, name)
        response = self._transport.get("folder/rename", query, is_idempotent=False)
        envelope, _ = parse_envelope(response, api_key=self._api_key)
        return parse_bool_result(envelope, "folder/rename")

    def list(
        self,
        folder_id: str = "0",
        only_folders: bool | None = None,
    ) -> FolderContents:
        query = _build_list_query(folder_id, only_folders)
        response = self._transport.get("folder/list", query, is_idempotent=True)
        envelope, _ = parse_envelope(response, api_key=self._api_key)
        return parse_folder_contents(envelope)


class AsyncFoldersService:
    """Asynchronous DoodStream Folder operations."""

    def __init__(self, transport: AsyncHttpTransport, api_key: str) -> None:
        self._transport = transport
        self._api_key = api_key

    async def create(self, name: str, parent_id: str | None = None) -> CreatedFolder:
        query = _build_create_query(name, parent_id)
        response = await self._transport.get("folder/create", query, is_idempotent=False)
        envelope, _ = parse_envelope(response, api_key=self._api_key)
        return parse_created_folder(envelope)

    async def rename(self, folder_id: str, name: str) -> bool:
        query = _build_rename_query(folder_id, name)
        response = await self._transport.get("folder/rename", query, is_idempotent=False)
        envelope, _ = parse_envelope(response, api_key=self._api_key)
        return parse_bool_result(envelope, "folder/rename")

    async def list(
        self,
        folder_id: str = "0",
        only_folders: bool | None = None,
    ) -> FolderContents:
        query = _build_list_query(folder_id, only_folders)
        response = await self._transport.get("folder/list", query, is_idempotent=True)
        envelope, _ = parse_envelope(response, api_key=self._api_key)
        return parse_folder_contents(envelope)
