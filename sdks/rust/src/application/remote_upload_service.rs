use std::fmt;
use std::sync::Arc;
use std::time::Duration;

use crate::domain::config::DEFAULT_MAX_RETRY_AFTER;
use crate::domain::errors::DoodStreamError;
use crate::domain::models::{
    AddRemoteUploadOptions, RemoteUploadActionOptions, RemoteUploadActionResult, RemoteUploadAdded,
    RemoteUploadItem, RemoteUploadSlots,
};
use crate::domain::ports::HttpTransport;
use crate::infrastructure::parsers::{
    parse_remote_upload_action_result, parse_remote_upload_added, parse_remote_upload_items,
    parse_remote_upload_slots,
};

use super::{require_non_empty, validate_http_url};

/// Service covering remote URL uploads and transfer actions.
#[derive(Clone)]
pub struct RemoteUploadService {
    transport: Arc<dyn HttpTransport>,
    api_key: String,
    max_retry_after: Duration,
}

impl RemoteUploadService {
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

    /// Calls `GET /upload/url` (mutating GET — never retried on 5xx).
    pub async fn add(
        &self,
        remote_url: &str,
        opts: Option<AddRemoteUploadOptions>,
    ) -> Result<RemoteUploadAdded, DoodStreamError> {
        let clean_url = validate_http_url(remote_url, "url")?;
        let mut query = vec![("url".to_string(), clean_url)];
        if let Some(o) = opts {
            if let Some(fld_id) = o.fld_id {
                let trimmed = fld_id.trim();
                if !trimmed.is_empty() {
                    query.push(("fld_id".to_string(), trimmed.to_string()));
                }
            }
            if let Some(new_title) = o.new_title {
                let trimmed = new_title.trim();
                if !trimmed.is_empty() {
                    query.push(("new_title".to_string(), trimmed.to_string()));
                }
            }
        }
        let resp = self.transport.get("/upload/url", &query, false).await?;
        parse_remote_upload_added(&resp, &self.api_key, self.max_retry_after)
    }

    /// Calls `GET /urlupload/list` (idempotent read).
    pub async fn list(&self) -> Result<Vec<RemoteUploadItem>, DoodStreamError> {
        let resp = self.transport.get("/urlupload/list", &[], true).await?;
        parse_remote_upload_items(&resp, &self.api_key, self.max_retry_after)
    }

    /// Calls `GET /urlupload/status` (idempotent read).
    pub async fn get_status(
        &self,
        file_code: &str,
    ) -> Result<Vec<RemoteUploadItem>, DoodStreamError> {
        let clean_code = require_non_empty(file_code, "file_code")?;
        let query = vec![("file_code".to_string(), clean_code)];
        let resp = self
            .transport
            .get("/urlupload/status", &query, true)
            .await?;
        parse_remote_upload_items(&resp, &self.api_key, self.max_retry_after)
    }

    /// Calls `GET /urlupload/slots` (idempotent read).
    pub async fn get_slots(&self) -> Result<RemoteUploadSlots, DoodStreamError> {
        let resp = self.transport.get("/urlupload/slots", &[], true).await?;
        parse_remote_upload_slots(&resp, &self.api_key, self.max_retry_after)
    }

    /// Calls `GET /urlupload/actions` (mutating GET — never retried on 5xx).
    pub async fn perform_actions(
        &self,
        opts: RemoteUploadActionOptions,
    ) -> Result<RemoteUploadActionResult, DoodStreamError> {
        let mut query = Vec::new();
        if opts.restart_errors {
            query.push(("restart_errors".to_string(), "1".to_string()));
        }
        if opts.clear_errors {
            query.push(("clear_errors".to_string(), "1".to_string()));
        }
        if opts.clear_all {
            query.push(("clear_all".to_string(), "1".to_string()));
        }
        if let Some(code) = opts.delete_code {
            let trimmed = code.trim();
            if !trimmed.is_empty() {
                query.push(("delete_code".to_string(), trimmed.to_string()));
            }
        }
        if query.is_empty() {
            return Err(DoodStreamError::Validation {
                param: "actions".to_string(),
                message: "at least one remote upload action must be specified".to_string(),
            });
        }
        let resp = self
            .transport
            .get("/urlupload/actions", &query, false)
            .await?;
        parse_remote_upload_action_result(&resp, &self.api_key, self.max_retry_after)
    }

    /// Convenience helper calling `perform_actions` with `restart_errors = true`.
    pub async fn restart_errors(&self) -> Result<RemoteUploadActionResult, DoodStreamError> {
        self.perform_actions(RemoteUploadActionOptions {
            restart_errors: true,
            ..Default::default()
        })
        .await
    }

    /// Convenience helper calling `perform_actions` with `clear_errors = true`.
    pub async fn clear_errors(&self) -> Result<RemoteUploadActionResult, DoodStreamError> {
        self.perform_actions(RemoteUploadActionOptions {
            clear_errors: true,
            ..Default::default()
        })
        .await
    }

    /// Convenience helper calling `perform_actions` with `clear_all = true`.
    pub async fn clear_all(&self) -> Result<RemoteUploadActionResult, DoodStreamError> {
        self.perform_actions(RemoteUploadActionOptions {
            clear_all: true,
            ..Default::default()
        })
        .await
    }

    /// Convenience helper calling `perform_actions` with `delete_code`.
    pub async fn delete_transfer(
        &self,
        file_code: &str,
    ) -> Result<RemoteUploadActionResult, DoodStreamError> {
        let clean_code = require_non_empty(file_code, "file_code")?;
        self.perform_actions(RemoteUploadActionOptions {
            delete_code: Some(clean_code),
            ..Default::default()
        })
        .await
    }
}

impl fmt::Debug for RemoteUploadService {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("RemoteUploadService")
            .field("api_key", &"[REDACTED]")
            .finish()
    }
}
