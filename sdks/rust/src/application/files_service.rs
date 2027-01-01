use std::fmt;
use std::sync::Arc;
use std::time::Duration;

use crate::domain::config::DEFAULT_MAX_RETRY_AFTER;
use crate::domain::errors::DoodStreamError;
use crate::domain::models::{
    FileImageItem, FileInfoItem, FileListItem, FileListOptions, FileListPage, FileStatusItem,
};
use crate::domain::ports::HttpTransport;
use crate::infrastructure::parsers::{
    parse_bool_result, parse_file_image_list, parse_file_info_list, parse_file_list_page,
    parse_file_status_list, parse_search_videos,
};

use super::{
    require_non_empty, require_positive_i64, require_range_i64, validate_created_timestamp,
    validate_file_codes,
};

/// Service covering file listing, status checks, info, images, rename, move, and search.
#[derive(Clone)]
pub struct FileService {
    transport: Arc<dyn HttpTransport>,
    api_key: String,
    max_retry_after: Duration,
}

impl FileService {
    pub fn new(transport: Arc<dyn HttpTransport>, api_key: String) -> Self {
        Self {
            transport,
            api_key,
            max_retry_after: DEFAULT_MAX_RETRY_AFTER,
        }
    }

    pub fn with_max_retry_after(mut self, max_retry_after: Duration) -> Self {
        self.max_retry_after = max_retry_after;
        self
    }

    /// Calls `GET /file/list` (idempotent read).
    pub async fn list(
        &self,
        opts: Option<FileListOptions>,
    ) -> Result<FileListPage, DoodStreamError> {
        let mut query = Vec::new();
        if let Some(o) = opts {
            if let Some(page) = o.page {
                require_positive_i64(page, "page")?;
                query.push(("page".to_string(), page.to_string()));
            }
            if let Some(per_page) = o.per_page {
                require_range_i64(per_page, 1, 200, "per_page")?;
                query.push(("per_page".to_string(), per_page.to_string()));
            }
            if let Some(fld_id) = o.fld_id {
                let trimmed = fld_id.trim();
                if !trimmed.is_empty() {
                    query.push(("fld_id".to_string(), trimmed.to_string()));
                }
            }
            if o.created_timestamp.is_some() && o.created_minutes_ago.is_some() {
                return Err(DoodStreamError::Validation {
                    param: "created".to_string(),
                    message: "specify either created_timestamp or created_minutes_ago, not both"
                        .to_string(),
                });
            }
            if let Some(ts) = o.created_timestamp {
                let valid = validate_created_timestamp(&ts)?;
                query.push(("created".to_string(), valid));
            }
            if let Some(mins) = o.created_minutes_ago {
                if mins < 0 {
                    return Err(DoodStreamError::Validation {
                        param: "created".to_string(),
                        message: "created minutes-ago value must be a non-negative integer"
                            .to_string(),
                    });
                }
                query.push(("created".to_string(), mins.to_string()));
            }
        }
        let resp = self.transport.get("/file/list", &query, true).await?;
        parse_file_list_page(&resp, &self.api_key, self.max_retry_after)
    }

    /// Calls `GET /file/check` (idempotent read; joins multiple codes with `,`).
    pub async fn check_status(
        &self,
        file_codes: &[&str],
    ) -> Result<Vec<FileStatusItem>, DoodStreamError> {
        let joined = validate_file_codes(file_codes)?;
        let query = vec![("file_code".to_string(), joined)];
        let resp = self.transport.get("/file/check", &query, true).await?;
        parse_file_status_list(&resp, &self.api_key, self.max_retry_after)
    }

    /// Calls `GET /file/info` (idempotent read; joins multiple codes with `,`).
    pub async fn get_info(
        &self,
        file_codes: &[&str],
    ) -> Result<Vec<FileInfoItem>, DoodStreamError> {
        let joined = validate_file_codes(file_codes)?;
        let query = vec![("file_code".to_string(), joined)];
        let resp = self.transport.get("/file/info", &query, true).await?;
        parse_file_info_list(&resp, &self.api_key, self.max_retry_after)
    }

    /// Calls `GET /file/image` (idempotent read; joins multiple codes with `,`).
    pub async fn get_images(
        &self,
        file_codes: &[&str],
    ) -> Result<Vec<FileImageItem>, DoodStreamError> {
        let joined = validate_file_codes(file_codes)?;
        let query = vec![("file_code".to_string(), joined)];
        let resp = self.transport.get("/file/image", &query, true).await?;
        parse_file_image_list(&resp, &self.api_key, self.max_retry_after)
    }

    /// Calls `GET /file/rename` (mutating GET — never retried on 5xx).
    pub async fn rename(&self, file_code: &str, title: &str) -> Result<bool, DoodStreamError> {
        let clean_code = require_non_empty(file_code, "file_code")?;
        let clean_title = require_non_empty(title, "title")?;
        let query = vec![
            ("file_code".to_string(), clean_code),
            ("title".to_string(), clean_title),
        ];
        let resp = self.transport.get("/file/rename", &query, false).await?;
        parse_bool_result(&resp, &self.api_key, self.max_retry_after)
    }

    /// Calls `GET /file/move` (mutating GET — never retried on 5xx; use `"0"` for root folder).
    pub async fn move_file(&self, file_code: &str, fld_id: &str) -> Result<bool, DoodStreamError> {
        let clean_code = require_non_empty(file_code, "file_code")?;
        let clean_fld = require_non_empty(fld_id, "fld_id")?;
        let query = vec![
            ("file_code".to_string(), clean_code),
            ("fld_id".to_string(), clean_fld),
        ];
        let resp = self.transport.get("/file/move", &query, false).await?;
        parse_bool_result(&resp, &self.api_key, self.max_retry_after)
    }

    /// Calls `GET /search/videos` (idempotent read).
    pub async fn search(&self, search_term: &str) -> Result<Vec<FileListItem>, DoodStreamError> {
        let clean_term = require_non_empty(search_term, "search_term")?;
        let query = vec![("search_term".to_string(), clean_term)];
        let resp = self.transport.get("/search/videos", &query, true).await?;
        parse_search_videos(&resp, &self.api_key, self.max_retry_after)
    }
}

impl fmt::Debug for FileService {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("FileService")
            .field("api_key", &"[REDACTED]")
            .finish()
    }
}
