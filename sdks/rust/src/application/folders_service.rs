use std::fmt;
use std::sync::Arc;
use std::time::Duration;

use crate::domain::config::DEFAULT_MAX_RETRY_AFTER;
use crate::domain::errors::DoodStreamError;
use crate::domain::models::{CreatedFolder, FolderContents, FolderListOptions};
use crate::domain::ports::HttpTransport;
use crate::infrastructure::parsers::{
    parse_bool_result, parse_created_folder, parse_folder_contents,
};

use super::require_non_empty;

/// Service covering folder creation, renaming, and listing.
#[derive(Clone)]
pub struct FolderService {
    transport: Arc<dyn HttpTransport>,
    api_key: String,
    max_retry_after: Duration,
}

impl FolderService {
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

    /// Calls `GET /folder/create` (mutating GET — never retried on 5xx).
    pub async fn create(
        &self,
        name: &str,
        parent_id: Option<&str>,
    ) -> Result<CreatedFolder, DoodStreamError> {
        let clean_name = require_non_empty(name, "name")?;
        let mut query = vec![("name".to_string(), clean_name)];
        if let Some(pid) = parent_id {
            let trimmed = pid.trim();
            if !trimmed.is_empty() {
                query.push(("parent_id".to_string(), trimmed.to_string()));
            }
        }
        let resp = self.transport.get("/folder/create", &query, false).await?;
        parse_created_folder(&resp, &self.api_key, self.max_retry_after)
    }

    /// Calls `GET /folder/rename` (mutating GET — never retried on 5xx).
    pub async fn rename(&self, fld_id: &str, name: &str) -> Result<bool, DoodStreamError> {
        let clean_id = require_non_empty(fld_id, "fld_id")?;
        let clean_name = require_non_empty(name, "name")?;
        let query = vec![
            ("fld_id".to_string(), clean_id),
            ("name".to_string(), clean_name),
        ];
        let resp = self.transport.get("/folder/rename", &query, false).await?;
        parse_bool_result(&resp, &self.api_key, self.max_retry_after)
    }

    /// Calls `GET /folder/list` (idempotent read; defaults `fld_id` to `"0"`).
    pub async fn list(
        &self,
        opts: Option<FolderListOptions>,
    ) -> Result<FolderContents, DoodStreamError> {
        let mut fld_id = "0".to_string();
        let mut query = Vec::new();
        if let Some(o) = opts {
            if let Some(id) = o.fld_id {
                let trimmed = id.trim();
                if !trimmed.is_empty() {
                    fld_id = trimmed.to_string();
                }
            }
            if o.only_folders {
                query.push(("only_folders".to_string(), "1".to_string()));
            }
        }
        query.push(("fld_id".to_string(), fld_id));
        let resp = self.transport.get("/folder/list", &query, true).await?;
        parse_folder_contents(&resp, &self.api_key, self.max_retry_after)
    }
}

impl fmt::Debug for FolderService {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("FolderService")
            .field("api_key", &"[REDACTED]")
            .finish()
    }
}
