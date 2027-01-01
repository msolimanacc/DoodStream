"""Shared JSON envelope validator and upstream-quirk normalizers."""

from __future__ import annotations

import json
from typing import Any

from ..domain.errors import (
    ApiError,
    AuthenticationError,
    NotFoundError,
    RateLimitError,
)
from ..domain.models import (
    AccountInfo,
    AccountStat,
    ClonedFile,
    CreatedFolder,
    DmcaItem,
    FileImageItem,
    FileInfoItem,
    FileListItem,
    FileListPage,
    FileStatusItem,
    FolderContents,
    FolderItem,
    RemoteUploadActionResult,
    RemoteUploadAdded,
    RemoteUploadItem,
    RemoteUploadSlots,
    ResponseMetadata,
    UploadedFile,
    UploadServer,
)
from ..domain.ports import HttpResponse
from .redact import create_redacted_snippet, redact_api_key

_AUTH_ERROR_PHRASES = (
    "invalid key",
    "invalid api key",
    "wrong auth",
    "unauthorized",
    "forbidden",
)


def _is_auth_failure_message(msg: str) -> bool:
    lowered = msg.lower()
    return any(phrase in lowered for phrase in _AUTH_ERROR_PHRASES)


def _parse_optional_int(value: Any) -> int | None:
    if value is None or isinstance(value, bool):
        return None
    if isinstance(value, int):
        return value
    if isinstance(value, float):
        return int(value) if value.is_integer() else None
    if isinstance(value, str):
        stripped = value.strip()
        if not stripped:
            return None
        try:
            return int(stripped)
        except ValueError:
            return None
    return None


def _parse_int(value: Any, field_name: str, default: int = 0) -> int:
    if value is None:
        return default
    parsed = _parse_optional_int(value)
    if parsed is None:
        raise ApiError(f"Expected integer for '{field_name}'.", status=200)
    return parsed


def _parse_bool(value: Any, field_name: str) -> bool:
    if isinstance(value, bool):
        return value
    if isinstance(value, int) and value in (0, 1):
        return value == 1
    if isinstance(value, str):
        lowered = value.strip().lower()
        if lowered in ("true", "1"):
            return True
        if lowered in ("false", "0"):
            return False
    raise ApiError(f"Expected boolean value for '{field_name}'.", status=200)


def _parse_str(value: Any, default: str = "") -> str:
    if value is None:
        return default
    return str(value)


def _parse_nullable_str(value: Any) -> str | None:
    if value is None:
        return None
    text = str(value)
    return text if text != "" else None


def _pick(obj: dict[str, Any], *keys: str) -> Any:
    for key in keys:
        if key in obj and obj[key] is not None and obj[key] != "":
            return obj[key]
    return None


def _require_dict(value: Any, context: str) -> dict[str, Any]:
    if not isinstance(value, dict):
        raise ApiError(f"Expected object payload for {context}.", status=200)
    return value


def _require_list(value: Any, context: str) -> list[Any]:
    if not isinstance(value, list):
        raise ApiError(f"Expected array payload for {context}.", status=200)
    return value


def try_read_envelope_status(body: str | None) -> int | None:
    """Best-effort extraction of envelope `status` (int or numeric string) for retry checks."""
    if not body:
        return None
    try:
        parsed = json.loads(body)
    except (ValueError, TypeError):
        return None
    if not isinstance(parsed, dict) or "status" not in parsed:
        return None
    return _parse_optional_int(parsed.get("status"))


def _raise_for_status(
    status: int,
    *,
    api_message: str | None,
    server_time: str | None,
    retry_after: float | None,
    body_snippet: str | None,
    api_key: str | None,
) -> None:
    safe_msg = redact_api_key(api_message, api_key) if api_message else None
    detail = safe_msg or body_snippet or f"HTTP {status}"

    if status in (401, 403) or (safe_msg and _is_auth_failure_message(safe_msg)):
        raise AuthenticationError(
            f"DoodStream authentication failed (status {status}): {detail}",
            status=status,
            api_message=safe_msg,
            server_time=server_time,
        )
    if status == 429:
        raise RateLimitError(
            f"DoodStream rate limit exceeded (status {status}): {detail}",
            status=status,
            api_message=safe_msg,
            server_time=server_time,
            retry_after=retry_after,
        )
    if status == 404:
        raise NotFoundError(
            f"DoodStream resource not found (status {status}): {detail}",
            status=status,
            api_message=safe_msg,
            server_time=server_time,
        )
    raise ApiError(
        f"DoodStream API error (status {status}): {detail}",
        status=status,
        api_message=safe_msg,
        server_time=server_time,
        body_snippet=body_snippet,
    )


def parse_envelope(
    response: HttpResponse,
    *,
    api_key: str | None = None,
) -> tuple[dict[str, Any], ResponseMetadata]:
    """Validates HTTP status and JSON envelope, requiring an explicit `status == 200`."""
    snippet = create_redacted_snippet(response.body, api_key)

    parsed: Any = None
    json_ok = False
    if response.body:
        try:
            parsed = json.loads(response.body)
            json_ok = isinstance(parsed, dict)
        except (ValueError, TypeError):
            json_ok = False

    if not (200 <= response.status_code <= 299):
        api_msg: str | None = None
        server_time: str | None = None
        effective_status = response.status_code
        if json_ok and isinstance(parsed, dict):
            raw_msg = parsed.get("msg")
            if raw_msg is not None:
                api_msg = str(raw_msg)
            server_time = _parse_nullable_str(parsed.get("server_time"))
            env_status = _parse_optional_int(parsed.get("status"))
            if env_status in (401, 403, 404, 429):
                effective_status = env_status
        _raise_for_status(
            effective_status,
            api_message=api_msg,
            server_time=server_time,
            retry_after=response.retry_after,
            body_snippet=snippet or None,
            api_key=api_key,
        )

    if not json_ok or not isinstance(parsed, dict):
        raise ApiError(
            f"DoodStream returned a non-JSON response (HTTP {response.status_code}): {snippet}",
            status=response.status_code,
            body_snippet=snippet or None,
        )

    raw_msg = parsed.get("msg")
    msg = redact_api_key(str(raw_msg), api_key) if raw_msg is not None else ""
    server_time = _parse_nullable_str(parsed.get("server_time"))

    if "status" not in parsed or parsed.get("status") is None:
        if msg and _is_auth_failure_message(msg):
            raise AuthenticationError(
                f"DoodStream authentication failed: {msg}",
                status=403,
                api_message=msg,
                server_time=server_time,
            )
        raise ApiError(
            f"DoodStream response is missing required envelope status: {snippet or msg}",
            status=response.status_code,
            api_message=msg or None,
            server_time=server_time,
            body_snippet=snippet or None,
        )

    envelope_status = _parse_optional_int(parsed.get("status"))
    if envelope_status is None:
        raise ApiError(
            f"DoodStream response has invalid envelope status: {snippet}",
            status=response.status_code,
            api_message=msg or None,
            server_time=server_time,
            body_snippet=snippet or None,
        )

    if envelope_status != 200:
        _raise_for_status(
            envelope_status,
            api_message=msg or None,
            server_time=server_time,
            retry_after=response.retry_after,
            body_snippet=snippet or None,
            api_key=api_key,
        )

    return parsed, ResponseMetadata(status=200, msg=msg, server_time=server_time)


def _parse_file_list_item(raw: Any) -> FileListItem:
    obj = _require_dict(raw, "FileListItem")
    return FileListItem(
        download_url=_parse_str(obj.get("download_url")),
        single_img=_parse_str(obj.get("single_img")),
        file_code=_parse_str(_pick(obj, "file_code", "filecode")),
        can_play=_parse_bool(obj.get("canplay"), "canplay"),
        length=_parse_int(obj.get("length"), "length"),
        views=_parse_int(obj.get("views"), "views"),
        uploaded=_parse_str(obj.get("uploaded")),
        is_public=_parse_bool(obj.get("public"), "public"),
        folder_id=_parse_str(_pick(obj, "fld_id", "folder_id")),
        title=_parse_str(obj.get("title")),
    )


def parse_account_info(envelope: dict[str, Any]) -> AccountInfo:
    res = _require_dict(envelope.get("result"), "account/info")
    raw_left = res.get("storage_left")
    if isinstance(raw_left, str) and raw_left.strip().lower() == "unlimited":
        storage_left = None
        is_unlimited = True
    elif raw_left is None:
        storage_left = None
        is_unlimited = False
    else:
        storage_left = _parse_int(raw_left, "storage_left")
        is_unlimited = False

    premium_raw = _pick(res, "premim_expire", "premium_expire")
    return AccountInfo(
        email=_parse_str(res.get("email")),
        balance=_parse_str(res.get("balance")),
        storage_used=_parse_int(res.get("storage_used"), "storage_used"),
        storage_left=storage_left,
        is_storage_unlimited=is_unlimited,
        premium_expire=_parse_nullable_str(premium_raw),
    )


def parse_account_stats(envelope: dict[str, Any]) -> list[AccountStat]:
    res = envelope.get("result")
    # Quirk #3: empty object `{}` ("Not enough reports data") normalizes to []
    if res is None or (isinstance(res, dict) and len(res) == 0):
        return []
    items = _require_list(res, "account/stats")
    return [
        AccountStat(
            profit_views=_parse_str(obj.get("profit_views")),
            downloads=_parse_int(obj.get("downloads"), "downloads"),
            views=_parse_int(obj.get("views"), "views"),
            day=_parse_str(obj.get("day")),
            profit_total=_parse_str(obj.get("profit_total")),
        )
        for obj in (_require_dict(item, "AccountStat") for item in items)
    ]


def parse_dmca_list(envelope: dict[str, Any]) -> list[DmcaItem]:
    items = _require_list(envelope.get("result"), "dmca/list")
    return [
        DmcaItem(
            reported_on=_parse_str(obj.get("reported_on")),
            protected_download=_parse_str(obj.get("protected_download")),
            protected_embed=_parse_str(obj.get("protected_embed")),
            file_code=_parse_str(_pick(obj, "file_code", "filecode")),
            folder_id=_parse_str(_pick(obj, "fld_id", "folder_id")),
            disabled_on=_parse_str(obj.get("disabled_on")),
        )
        for obj in (_require_dict(item, "DmcaItem") for item in items)
    ]


def parse_upload_server(envelope: dict[str, Any]) -> UploadServer:
    url = envelope.get("result")
    if not isinstance(url, str) or not url.strip():
        raise ApiError("Expected non-empty upload server URL string.", status=200)
    return UploadServer(url=url.strip())


def parse_uploaded_files(envelope: dict[str, Any]) -> list[UploadedFile]:
    items = _require_list(envelope.get("result"), "upload/local")
    return [
        UploadedFile(
            download_url=_parse_str(obj.get("download_url")),
            single_img=_parse_str(obj.get("single_img")),
            status=_parse_int(obj.get("status"), "status"),
            file_code=_parse_str(_pick(obj, "filecode", "file_code")),
            splash_img=_parse_str(obj.get("splash_img")),
            can_play=_parse_bool(obj.get("canplay"), "canplay"),
            size=_parse_int(obj.get("size"), "size"),
            length=_parse_int(obj.get("length"), "length"),
            uploaded=_parse_str(obj.get("uploaded")),
            protected_embed=_parse_str(obj.get("protected_embed")),
            protected_download=_parse_str(_pick(obj, "protected_dl", "protected_download")),
            title=_parse_str(obj.get("title")),
        )
        for obj in (_require_dict(item, "UploadedFile") for item in items)
    ]


def parse_cloned_file(envelope: dict[str, Any]) -> ClonedFile:
    res = _require_dict(envelope.get("result"), "file/clone")
    return ClonedFile(
        embed_url=_parse_str(res.get("embed_url")),
        download_url=_parse_str(res.get("download_url")),
        protected_download=_parse_str(_pick(res, "protected_download", "protected_dl")),
        protected_embed=_parse_str(res.get("protected_embed")),
        file_code=_parse_str(_pick(res, "filecode", "file_code")),
    )


def parse_remote_upload_added(envelope: dict[str, Any]) -> RemoteUploadAdded:
    res = _require_dict(envelope.get("result"), "upload/url")
    return RemoteUploadAdded(
        file_code=_parse_str(_pick(res, "filecode", "file_code")),
        new_title=_parse_str(envelope.get("new_title")),
        total_slots=_parse_int(envelope.get("total_slots"), "total_slots"),
        used_slots=_parse_int(envelope.get("used_slots"), "used_slots"),
    )


def parse_remote_upload_items(envelope: dict[str, Any]) -> list[RemoteUploadItem]:
    items = _require_list(envelope.get("result"), "urlupload/list")
    return [
        RemoteUploadItem(
            bytes_total=_parse_int(obj.get("bytes_total"), "bytes_total"),
            created=_parse_str(obj.get("created")),
            remote_url=_parse_str(obj.get("remote_url")),
            status=_parse_str(obj.get("status")),
            file_code=_parse_str(_pick(obj, "file_code", "filecode")),
            bytes_downloaded=_parse_int(obj.get("bytes_downloaded"), "bytes_downloaded"),
            folder_id=_parse_str(_pick(obj, "folder_id", "fld_id")),
        )
        for obj in (_require_dict(item, "RemoteUploadItem") for item in items)
    ]


def parse_remote_upload_slots(envelope: dict[str, Any]) -> RemoteUploadSlots:
    return RemoteUploadSlots(
        total_slots=_parse_int(envelope.get("total_slots"), "total_slots"),
        used_slots=_parse_int(envelope.get("used_slots"), "used_slots"),
    )


def parse_remote_upload_action_result(meta: ResponseMetadata) -> RemoteUploadActionResult:
    return RemoteUploadActionResult(
        msg=meta.msg,
        status=meta.status,
        server_time=meta.server_time or "",
    )


def parse_created_folder(envelope: dict[str, Any]) -> CreatedFolder:
    res = _require_dict(envelope.get("result"), "folder/create")
    return CreatedFolder(folder_id=_parse_str(_pick(res, "fld_id", "folder_id")))


def parse_bool_result(envelope: dict[str, Any], context: str) -> bool:
    return _parse_bool(envelope.get("result"), f"{context}.result")


def parse_folder_contents(envelope: dict[str, Any]) -> FolderContents:
    res = _require_dict(envelope.get("result"), "folder/list")
    raw_folders = res.get("folders")
    raw_files = res.get("files")
    folders = (
        []
        if raw_folders is None
        else [
            FolderItem(
                name=_parse_str(obj.get("name")),
                code=_parse_str(obj.get("code")),
                folder_id=_parse_str(_pick(obj, "fld_id", "folder_id")),
            )
            for obj in (
                _require_dict(item, "FolderItem")
                for item in _require_list(raw_folders, "folder/list.folders")
            )
        ]
    )
    files = (
        []
        if raw_files is None
        else [
            _parse_file_list_item(item)
            for item in _require_list(raw_files, "folder/list.files")
        ]
    )
    return FolderContents(folders=folders, files=files)


def parse_file_list_page(envelope: dict[str, Any]) -> FileListPage:
    res = _require_dict(envelope.get("result"), "file/list")
    raw_files = res.get("files")
    files = (
        []
        if raw_files is None
        else [
            _parse_file_list_item(item)
            for item in _require_list(raw_files, "file/list.files")
        ]
    )
    return FileListPage(
        total_pages=_parse_int(res.get("total_pages"), "total_pages"),
        results_total=_parse_int(res.get("results_total"), "results_total"),
        results=_parse_int(res.get("results"), "results"),
        files=files,
    )


def parse_file_statuses(envelope: dict[str, Any]) -> list[FileStatusItem]:
    items = _require_list(envelope.get("result"), "file/check")
    return [
        FileStatusItem(
            status=_parse_str(obj.get("status")),
            file_code=_parse_str(_pick(obj, "filecode", "file_code")),
        )
        for obj in (_require_dict(item, "FileStatusItem") for item in items)
    ]


def parse_file_infos(envelope: dict[str, Any]) -> list[FileInfoItem]:
    items = _require_list(envelope.get("result"), "file/info")
    return [
        FileInfoItem(
            single_img=_parse_str(obj.get("single_img")),
            status=_parse_int(obj.get("status"), "status"),
            file_code=_parse_str(_pick(obj, "filecode", "file_code")),
            splash_img=_parse_str(obj.get("splash_img")),
            can_play=_parse_bool(obj.get("canplay"), "canplay"),
            size=_parse_int(obj.get("size"), "size"),
            views=_parse_int(obj.get("views"), "views"),
            length=_parse_int(obj.get("length"), "length"),
            uploaded=_parse_str(obj.get("uploaded")),
            last_view=_parse_nullable_str(obj.get("last_view")),
            protected_embed=_parse_str(obj.get("protected_embed")),
            protected_download=_parse_str(_pick(obj, "protected_dl", "protected_download")),
            title=_parse_str(obj.get("title")),
        )
        for obj in (_require_dict(item, "FileInfoItem") for item in items)
    ]


def parse_file_images(envelope: dict[str, Any]) -> list[FileImageItem]:
    items = _require_list(envelope.get("result"), "file/image")
    return [
        FileImageItem(
            status=_parse_int(obj.get("status"), "status"),
            file_code=_parse_str(_pick(obj, "filecode", "file_code")),
            title=_parse_str(obj.get("title")),
            single_img=_parse_str(obj.get("single_img")),
            thumb_img=_parse_str(obj.get("thumb_img")),
            splash_img=_parse_str(obj.get("splash_img")),
        )
        for obj in (_require_dict(item, "FileImageItem") for item in items)
    ]


def parse_search_videos(
    envelope: dict[str, Any],
    *,
    api_key: str | None = None,
) -> list[FileListItem]:
    """Strict quirk #7 parser for `search/videos`."""
    res = envelope.get("result")
    if res is None:
        return []
    if isinstance(res, list):
        return [_parse_file_list_item(item) for item in res]
    if isinstance(res, dict) and len(res) == 0:
        return []
    if isinstance(res, str):
        normalized = res.strip().lower()
        if normalized in ("", "true", "false"):
            return []
        snippet = create_redacted_snippet(res, api_key)
        raise ApiError(
            f"Unexpected string result for search/videos: {snippet}",
            status=200,
            body_snippet=snippet or None,
        )
    raise ApiError(
        f"Unexpected result type for search/videos: {type(res).__name__}",
        status=200,
    )
