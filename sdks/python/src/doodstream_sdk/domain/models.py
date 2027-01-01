"""Immutable Pydantic v2 domain models for all DoodStream API operations."""

from __future__ import annotations

from collections.abc import Sequence

from pydantic import BaseModel, ConfigDict, Field


class _FrozenModel(BaseModel):
    model_config = ConfigDict(frozen=True)


class ResponseMetadata(_FrozenModel):
    """Parsed envelope metadata returned alongside unwrapped payloads."""

    status: int
    msg: str
    server_time: str | None = None


class AccountInfo(_FrozenModel):
    email: str
    balance: str
    storage_used: int
    storage_left: int | None
    is_storage_unlimited: bool
    premium_expire: str | None = None


class AccountStat(_FrozenModel):
    profit_views: str
    downloads: int
    views: int
    day: str
    profit_total: str


class DmcaItem(_FrozenModel):
    reported_on: str
    protected_download: str
    protected_embed: str
    file_code: str
    folder_id: str
    disabled_on: str


class UploadServer(_FrozenModel):
    url: str


class UploadedFile(_FrozenModel):
    download_url: str
    single_img: str
    status: int
    file_code: str
    splash_img: str
    can_play: bool
    size: int
    length: int
    uploaded: str
    protected_embed: str
    protected_download: str
    title: str


class ClonedFile(_FrozenModel):
    embed_url: str
    download_url: str
    protected_download: str
    protected_embed: str
    file_code: str


class RemoteUploadAdded(_FrozenModel):
    file_code: str
    new_title: str
    total_slots: int
    used_slots: int


class RemoteUploadItem(_FrozenModel):
    bytes_total: int
    created: str
    remote_url: str
    status: str
    file_code: str
    bytes_downloaded: int
    folder_id: str


class RemoteUploadSlots(_FrozenModel):
    total_slots: int
    used_slots: int


class RemoteUploadActionOptions(_FrozenModel):
    restart_errors: bool = False
    clear_errors: bool = False
    clear_all: bool = False
    delete_code: str | None = None


class RemoteUploadActionResult(_FrozenModel):
    msg: str
    status: int
    server_time: str


class CreatedFolder(_FrozenModel):
    folder_id: str


class FolderItem(_FrozenModel):
    name: str
    code: str
    folder_id: str


class FileListItem(_FrozenModel):
    download_url: str
    single_img: str
    file_code: str
    can_play: bool
    length: int
    views: int
    uploaded: str
    is_public: bool
    folder_id: str
    title: str


class FolderContents(_FrozenModel):
    folders: list[FolderItem] = Field(default_factory=list)
    files: list[FileListItem] = Field(default_factory=list)


class FileListPage(_FrozenModel):
    total_pages: int
    results_total: int
    results: int
    files: list[FileListItem] = Field(default_factory=list)


class FileStatusItem(_FrozenModel):
    status: str
    file_code: str


class FileInfoItem(_FrozenModel):
    single_img: str
    status: int
    file_code: str
    splash_img: str
    can_play: bool
    size: int
    views: int
    length: int
    uploaded: str
    last_view: str | None = None
    protected_embed: str
    protected_download: str
    title: str


class FileImageItem(_FrozenModel):
    status: int
    file_code: str
    title: str
    single_img: str
    thumb_img: str
    splash_img: str


class SubtitleTrack(_FrozenModel):
    file_url: str
    label: str


class EmbedUrlOptions(_FrozenModel):
    poster_url: str | None = None
    subtitles: Sequence[SubtitleTrack] | None = None
    subtitle_json_url: str | None = None
