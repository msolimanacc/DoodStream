use serde::{Deserialize, Serialize};

/// Envelope metadata extracted from a DoodStream response.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ResponseMetadata {
    pub status: u16,
    pub msg: String,
    pub server_time: Option<String>,
}

/// Normalized output from `GET /account/info`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct AccountInfo {
    pub email: String,
    pub balance: String,
    pub storage_used: i64,
    pub storage_left: Option<i64>,
    pub is_storage_unlimited: bool,
    pub premium_expire: Option<String>,
}

/// Daily stats entry from `GET /account/stats`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct AccountStat {
    pub profit_views: String,
    pub downloads: i64,
    pub views: i64,
    pub day: String,
    pub profit_total: String,
}

/// Optional filters for `GET /account/stats`.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct AccountStatsOptions {
    pub last: Option<i64>,
    pub from_date: Option<String>,
    pub to_date: Option<String>,
}

/// DMCA report item from `GET /dmca/list`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct DmcaItem {
    pub reported_on: String,
    pub protected_download: String,
    pub protected_embed: String,
    pub file_code: String,
    pub fld_id: String,
    pub disabled_on: String,
}

/// Optional pagination for `GET /dmca/list`.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct DmcaListOptions {
    pub per_page: Option<i64>,
    pub page: Option<i64>,
}

/// Dynamic upload endpoint from `GET /upload/server`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct UploadServer {
    pub url: String,
}

/// Uploaded file entry returned by `POST {uploadServerUrl}`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct UploadedFile {
    pub download_url: String,
    pub single_img: String,
    pub status: i64,
    pub file_code: String,
    pub splash_img: String,
    pub can_play: bool,
    pub size: i64,
    pub length: i64,
    pub uploaded: String,
    pub protected_embed: String,
    pub protected_download: String,
    pub title: String,
}

/// Normalized result of `GET /file/clone`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ClonedFile {
    pub embed_url: String,
    pub download_url: String,
    pub protected_download: String,
    pub protected_embed: String,
    pub file_code: String,
}

/// Normalized result of `GET /upload/url`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RemoteUploadAdded {
    pub file_code: String,
    pub new_title: String,
    pub total_slots: i64,
    pub used_slots: i64,
}

/// Optional parameters for `GET /upload/url`.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct AddRemoteUploadOptions {
    pub fld_id: Option<String>,
    pub new_title: Option<String>,
}

/// Transfer entry from `GET /urlupload/list` or `GET /urlupload/status`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RemoteUploadItem {
    pub bytes_total: i64,
    pub created: String,
    pub remote_url: String,
    pub status: String,
    pub file_code: String,
    pub bytes_downloaded: i64,
    pub fld_id: String,
}

/// Slot counts from `GET /urlupload/slots`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RemoteUploadSlots {
    pub total_slots: i64,
    pub used_slots: i64,
}

/// Flags for `GET /urlupload/actions`.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct RemoteUploadActionOptions {
    pub restart_errors: bool,
    pub clear_errors: bool,
    pub clear_all: bool,
    pub delete_code: Option<String>,
}

/// Envelope metadata returned by `GET /urlupload/actions`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RemoteUploadActionResult {
    pub msg: String,
    pub status: u16,
    pub server_time: Option<String>,
}

/// Normalized result of `GET /folder/create`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct CreatedFolder {
    pub fld_id: String,
}

/// Folder item from `GET /folder/list`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct FolderItem {
    pub name: String,
    pub code: String,
    pub fld_id: String,
}

/// Optional filters for `GET /folder/list`.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct FolderListOptions {
    pub fld_id: Option<String>,
    pub only_folders: bool,
}

/// Shared file listing item used by `folder/list`, `file/list`, and `search/videos`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct FileListItem {
    pub download_url: String,
    pub single_img: String,
    pub file_code: String,
    pub can_play: bool,
    pub length: i64,
    pub views: i64,
    pub uploaded: String,
    pub is_public: bool,
    pub fld_id: String,
    pub title: String,
}

/// Normalized output from `GET /folder/list`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct FolderContents {
    pub folders: Vec<FolderItem>,
    pub files: Vec<FileListItem>,
}

/// Optional filters for `GET /file/list`.
/// Set at most one of `created_timestamp` (`"YYYY-MM-DD HH:MM:SS"`) or `created_minutes_ago` (`>= 0`).
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct FileListOptions {
    pub page: Option<i64>,
    pub per_page: Option<i64>,
    pub fld_id: Option<String>,
    pub created_timestamp: Option<String>,
    pub created_minutes_ago: Option<i64>,
}

/// Normalized pagination output from `GET /file/list`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct FileListPage {
    pub total_pages: i64,
    pub results_total: i64,
    pub results: i64,
    pub files: Vec<FileListItem>,
}

/// File status item from `GET /file/check`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct FileStatusItem {
    pub status: String,
    pub file_code: String,
}

/// Detailed file metadata item from `GET /file/info`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct FileInfoItem {
    pub single_img: String,
    pub status: i64,
    pub file_code: String,
    pub splash_img: String,
    pub can_play: bool,
    pub size: i64,
    pub views: i64,
    pub length: i64,
    pub uploaded: String,
    pub last_view: Option<String>,
    pub protected_embed: String,
    pub protected_download: String,
    pub title: String,
}

/// Thumbnail/splash URLs from `GET /file/image`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct FileImageItem {
    pub status: i64,
    pub file_code: String,
    pub title: String,
    pub single_img: String,
    pub thumb_img: String,
    pub splash_img: String,
}

/// Remote subtitle track for embed URL builders.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SubtitleTrack {
    pub file_url: String,
    pub label: String,
}

/// Options for [`crate::ExtrasService::build_embed_url`].
/// `subtitles` and `subtitle_json_url` are mutually exclusive.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct EmbedUrlOptions {
    pub poster_url: Option<String>,
    pub subtitles: Vec<SubtitleTrack>,
    pub subtitle_json_url: Option<String>,
}
