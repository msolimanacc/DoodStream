"""File management and search API service (sync and async)."""

from __future__ import annotations

from collections.abc import Sequence

from ..domain.models import (
    FileImageItem,
    FileInfoItem,
    FileListItem,
    FileListPage,
    FileStatusItem,
)
from ..domain.ports import AsyncHttpTransport, HttpTransport
from ..infrastructure.parsers import (
    parse_bool_result,
    parse_envelope,
    parse_file_images,
    parse_file_infos,
    parse_file_list_page,
    parse_file_statuses,
    parse_search_videos,
)
from .validation import (
    join_file_codes,
    require_non_empty,
    validate_created_param,
    validate_int_range,
)


def _build_list_query(
    page: int | None,
    per_page: int | None,
    folder_id: str | None,
    created: str | int | None,
) -> dict[str, str | None]:
    validated_page = validate_int_range(page, "page", min_value=1)
    validated_per_page = validate_int_range(per_page, "per_page", min_value=1, max_value=200)
    return {
        "page": str(validated_page) if validated_page is not None else None,
        "per_page": str(validated_per_page) if validated_per_page is not None else None,
        "fld_id": folder_id.strip() if folder_id and folder_id.strip() else None,
        "created": validate_created_param(created),
    }


def _build_rename_query(file_code: str, title: str) -> dict[str, str | None]:
    return {
        "file_code": require_non_empty(file_code, "file_code"),
        "title": require_non_empty(title, "title"),
    }


def _build_move_query(file_code: str, folder_id: str) -> dict[str, str | None]:
    return {
        "file_code": require_non_empty(file_code, "file_code"),
        "fld_id": require_non_empty(folder_id, "folder_id"),
    }


class FilesService:
    """Synchronous DoodStream File operations."""

    def __init__(self, transport: HttpTransport, api_key: str) -> None:
        self._transport = transport
        self._api_key = api_key

    def list(
        self,
        page: int | None = None,
        per_page: int | None = None,
        folder_id: str | None = None,
        created: str | int | None = None,
    ) -> FileListPage:
        query = _build_list_query(page, per_page, folder_id, created)
        response = self._transport.get("file/list", query, is_idempotent=True)
        envelope, _ = parse_envelope(response, api_key=self._api_key)
        return parse_file_list_page(envelope)

    def check_status(self, file_codes: str | Sequence[str]) -> list[FileStatusItem]:
        query = {"file_code": join_file_codes(file_codes)}
        response = self._transport.get("file/check", query, is_idempotent=True)
        envelope, _ = parse_envelope(response, api_key=self._api_key)
        return parse_file_statuses(envelope)

    def get_info(self, file_codes: str | Sequence[str]) -> list[FileInfoItem]:
        query = {"file_code": join_file_codes(file_codes)}
        response = self._transport.get("file/info", query, is_idempotent=True)
        envelope, _ = parse_envelope(response, api_key=self._api_key)
        return parse_file_infos(envelope)

    def get_images(self, file_codes: str | Sequence[str]) -> list[FileImageItem]:
        query = {"file_code": join_file_codes(file_codes)}
        response = self._transport.get("file/image", query, is_idempotent=True)
        envelope, _ = parse_envelope(response, api_key=self._api_key)
        return parse_file_images(envelope)

    def rename(self, file_code: str, title: str) -> bool:
        query = _build_rename_query(file_code, title)
        response = self._transport.get("file/rename", query, is_idempotent=False)
        envelope, _ = parse_envelope(response, api_key=self._api_key)
        return parse_bool_result(envelope, "file/rename")

    def move(self, file_code: str, folder_id: str) -> bool:
        query = _build_move_query(file_code, folder_id)
        response = self._transport.get("file/move", query, is_idempotent=False)
        envelope, _ = parse_envelope(response, api_key=self._api_key)
        return parse_bool_result(envelope, "file/move")

    def search(self, search_term: str) -> list[FileListItem]:
        query = {"search_term": require_non_empty(search_term, "search_term")}
        response = self._transport.get("search/videos", query, is_idempotent=True)
        envelope, _ = parse_envelope(response, api_key=self._api_key)
        return parse_search_videos(envelope, api_key=self._api_key)


class AsyncFilesService:
    """Asynchronous DoodStream File operations."""

    def __init__(self, transport: AsyncHttpTransport, api_key: str) -> None:
        self._transport = transport
        self._api_key = api_key

    async def list(
        self,
        page: int | None = None,
        per_page: int | None = None,
        folder_id: str | None = None,
        created: str | int | None = None,
    ) -> FileListPage:
        query = _build_list_query(page, per_page, folder_id, created)
        response = await self._transport.get("file/list", query, is_idempotent=True)
        envelope, _ = parse_envelope(response, api_key=self._api_key)
        return parse_file_list_page(envelope)

    async def check_status(self, file_codes: str | Sequence[str]) -> list[FileStatusItem]:
        query = {"file_code": join_file_codes(file_codes)}
        response = await self._transport.get("file/check", query, is_idempotent=True)
        envelope, _ = parse_envelope(response, api_key=self._api_key)
        return parse_file_statuses(envelope)

    async def get_info(self, file_codes: str | Sequence[str]) -> list[FileInfoItem]:
        query = {"file_code": join_file_codes(file_codes)}
        response = await self._transport.get("file/info", query, is_idempotent=True)
        envelope, _ = parse_envelope(response, api_key=self._api_key)
        return parse_file_infos(envelope)

    async def get_images(self, file_codes: str | Sequence[str]) -> list[FileImageItem]:
        query = {"file_code": join_file_codes(file_codes)}
        response = await self._transport.get("file/image", query, is_idempotent=True)
        envelope, _ = parse_envelope(response, api_key=self._api_key)
        return parse_file_images(envelope)

    async def rename(self, file_code: str, title: str) -> bool:
        query = _build_rename_query(file_code, title)
        response = await self._transport.get("file/rename", query, is_idempotent=False)
        envelope, _ = parse_envelope(response, api_key=self._api_key)
        return parse_bool_result(envelope, "file/rename")

    async def move(self, file_code: str, folder_id: str) -> bool:
        query = _build_move_query(file_code, folder_id)
        response = await self._transport.get("file/move", query, is_idempotent=False)
        envelope, _ = parse_envelope(response, api_key=self._api_key)
        return parse_bool_result(envelope, "file/move")

    async def search(self, search_term: str) -> list[FileListItem]:
        query = {"search_term": require_non_empty(search_term, "search_term")}
        response = await self._transport.get("search/videos", query, is_idempotent=True)
        envelope, _ = parse_envelope(response, api_key=self._api_key)
        return parse_search_videos(envelope, api_key=self._api_key)
