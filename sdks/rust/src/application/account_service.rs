use std::fmt;
use std::sync::Arc;
use std::time::Duration;

use crate::domain::config::DEFAULT_MAX_RETRY_AFTER;
use crate::domain::errors::DoodStreamError;
use crate::domain::models::{
    AccountInfo, AccountStat, AccountStatsOptions, DmcaItem, DmcaListOptions,
};
use crate::domain::ports::HttpTransport;
use crate::infrastructure::parsers::{parse_account_info, parse_account_stats, parse_dmca_list};

use super::{require_positive_i64, validate_iso_date};

/// Service covering account info, account reports/stats, and DMCA listings.
#[derive(Clone)]
pub struct AccountService {
    transport: Arc<dyn HttpTransport>,
    api_key: String,
    max_retry_after: Duration,
}

impl AccountService {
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

    /// Calls `GET /account/info` (idempotent read).
    pub async fn get_info(&self) -> Result<AccountInfo, DoodStreamError> {
        let resp = self.transport.get("/account/info", &[], true).await?;
        parse_account_info(&resp, &self.api_key, self.max_retry_after)
    }

    /// Calls `GET /account/stats` (idempotent read).
    pub async fn get_stats(
        &self,
        opts: Option<AccountStatsOptions>,
    ) -> Result<Vec<AccountStat>, DoodStreamError> {
        let mut query = Vec::new();
        if let Some(o) = opts {
            if let Some(last) = o.last {
                require_positive_i64(last, "last")?;
                query.push(("last".to_string(), last.to_string()));
            }
            if let Some(from) = o.from_date {
                let valid = validate_iso_date(&from, "from_date")?;
                query.push(("from_date".to_string(), valid));
            }
            if let Some(to) = o.to_date {
                let valid = validate_iso_date(&to, "to_date")?;
                query.push(("to_date".to_string(), valid));
            }
        }
        let resp = self.transport.get("/account/stats", &query, true).await?;
        parse_account_stats(&resp, &self.api_key, self.max_retry_after)
    }

    /// Calls `GET /dmca/list` (idempotent read).
    pub async fn get_dmca_list(
        &self,
        opts: Option<DmcaListOptions>,
    ) -> Result<Vec<DmcaItem>, DoodStreamError> {
        let mut query = Vec::new();
        if let Some(o) = opts {
            if let Some(per_page) = o.per_page {
                require_positive_i64(per_page, "per_page")?;
                query.push(("per_page".to_string(), per_page.to_string()));
            }
            if let Some(page) = o.page {
                require_positive_i64(page, "page")?;
                query.push(("page".to_string(), page.to_string()));
            }
        }
        let resp = self.transport.get("/dmca/list", &query, true).await?;
        parse_dmca_list(&resp, &self.api_key, self.max_retry_after)
    }
}

impl fmt::Debug for AccountService {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("AccountService")
            .field("api_key", &"[REDACTED]")
            .finish()
    }
}
