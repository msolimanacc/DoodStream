use std::fmt;
use std::sync::{Arc, Mutex};
use std::time::Duration;

use tokio::time::Instant;
use url::Url;

use super::errors::DoodStreamError;
use super::ports::{BoxFuture, HttpTransport, RateLimiter};

pub const DEFAULT_BASE_URL: &str = "https://doodapi.co/api";
pub const DEFAULT_EMBED_BASE_URL: &str = "https://dood.so";
pub const DEFAULT_TIMEOUT: Duration = Duration::from_secs(30);
pub const DEFAULT_UPLOAD_TIMEOUT: Duration = Duration::from_secs(600);
pub const DEFAULT_MAX_RETRIES: u32 = 3;
pub const DEFAULT_BASE_DELAY: Duration = Duration::from_millis(500);
pub const DEFAULT_MAX_DELAY: Duration = Duration::from_secs(30);
pub const DEFAULT_MAX_RETRY_AFTER: Duration = Duration::from_secs(60);
pub const DEFAULT_USER_AGENT: &str = concat!("doodstream-rust-sdk/", env!("CARGO_PKG_VERSION"));

const REDACTED: &str = "[REDACTED]";

/// Retry configuration applied inside `RetryTransport`.
#[derive(Debug, Clone)]
pub struct RetryPolicy {
    pub max_retries: u32,
    pub base_delay: Duration,
    pub max_delay: Duration,
    pub max_retry_after: Duration,
    /// Fractional jitter multiplier in `[0.0, 1.0]`.
    pub jitter: f64,
}

impl Default for RetryPolicy {
    fn default() -> Self {
        Self {
            max_retries: DEFAULT_MAX_RETRIES,
            base_delay: DEFAULT_BASE_DELAY,
            max_delay: DEFAULT_MAX_DELAY,
            max_retry_after: DEFAULT_MAX_RETRY_AFTER,
            jitter: 0.25,
        }
    }
}

/// Optional fixed-interval rate limiter (disabled by default; e.g. 10 req/s when enabled).
pub struct FixedRateLimiter {
    interval: Duration,
    next_slot: Mutex<Instant>,
}

impl FixedRateLimiter {
    pub fn per_second(requests_per_second: u32) -> Self {
        let rps = requests_per_second.max(1);
        let interval = Duration::from_secs(1) / rps;
        Self {
            interval,
            next_slot: Mutex::new(Instant::now()),
        }
    }
}

impl fmt::Debug for FixedRateLimiter {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("FixedRateLimiter")
            .field("interval", &self.interval)
            .finish()
    }
}

impl RateLimiter for FixedRateLimiter {
    fn acquire(&self) -> BoxFuture<'_, Result<(), DoodStreamError>> {
        let wait_until = {
            let mut guard = match self.next_slot.lock() {
                Ok(g) => g,
                Err(poisoned) => poisoned.into_inner(),
            };
            let now = Instant::now();
            let scheduled = if *guard > now { *guard } else { now };
            *guard = scheduled + self.interval;
            scheduled
        };
        Box::pin(async move {
            let now = Instant::now();
            if wait_until > now {
                tokio::time::sleep_until(wait_until).await;
            }
            Ok(())
        })
    }
}

/// Configuration for [`crate::DoodStreamClient`].
///
/// The `Debug` implementation always redacts `api_key`.
#[derive(Clone)]
pub struct DoodStreamConfig {
    pub api_key: String,
    pub base_url: String,
    pub embed_base_url: String,
    pub timeout: Duration,
    pub upload_timeout: Duration,
    pub retry_policy: RetryPolicy,
    pub rate_limiter: Option<Arc<dyn RateLimiter>>,
    pub transport: Option<Arc<dyn HttpTransport>>,
    pub user_agent: String,
    pub rng: Option<Arc<dyn Fn() -> f64 + Send + Sync>>,
}

impl DoodStreamConfig {
    pub fn new(api_key: impl Into<String>) -> Self {
        Self {
            api_key: api_key.into(),
            base_url: DEFAULT_BASE_URL.to_string(),
            embed_base_url: DEFAULT_EMBED_BASE_URL.to_string(),
            timeout: DEFAULT_TIMEOUT,
            upload_timeout: DEFAULT_UPLOAD_TIMEOUT,
            retry_policy: RetryPolicy::default(),
            rate_limiter: None,
            transport: None,
            user_agent: DEFAULT_USER_AGENT.to_string(),
            rng: None,
        }
    }

    pub fn base_url(mut self, base_url: impl Into<String>) -> Self {
        self.base_url = base_url.into();
        self
    }

    pub fn embed_base_url(mut self, embed_base_url: impl Into<String>) -> Self {
        self.embed_base_url = embed_base_url.into();
        self
    }

    pub fn timeout(mut self, timeout: Duration) -> Self {
        self.timeout = timeout;
        self
    }

    pub fn upload_timeout(mut self, upload_timeout: Duration) -> Self {
        self.upload_timeout = upload_timeout;
        self
    }

    pub fn retry_policy(mut self, retry_policy: RetryPolicy) -> Self {
        self.retry_policy = retry_policy;
        self
    }

    pub fn rate_limiter(mut self, rate_limiter: Arc<dyn RateLimiter>) -> Self {
        self.rate_limiter = Some(rate_limiter);
        self
    }

    /// Enables the default 10 req/s client-side rate limiter.
    pub fn with_default_rate_limiter(mut self) -> Self {
        self.rate_limiter = Some(Arc::new(FixedRateLimiter::per_second(10)));
        self
    }

    pub fn transport(mut self, transport: Arc<dyn HttpTransport>) -> Self {
        self.transport = Some(transport);
        self
    }

    pub fn user_agent(mut self, user_agent: impl Into<String>) -> Self {
        self.user_agent = user_agent.into();
        self
    }

    pub fn rng(mut self, rng: Arc<dyn Fn() -> f64 + Send + Sync>) -> Self {
        self.rng = Some(rng);
        self
    }

    /// Validates and returns a normalized copy with trailing slashes stripped.
    pub fn normalized(&self) -> Result<Self, DoodStreamError> {
        let api_key = self.api_key.trim().to_string();
        if api_key.is_empty() {
            return Err(DoodStreamError::Validation {
                param: "api_key".to_string(),
                message: "api_key must not be empty".to_string(),
            });
        }

        let base_url = validate_base_url(&self.base_url, "base_url")?;
        let embed_base_url = validate_base_url(&self.embed_base_url, "embed_base_url")?;
        let user_agent = if self.user_agent.trim().is_empty() {
            DEFAULT_USER_AGENT.to_string()
        } else {
            self.user_agent.trim().to_string()
        };

        let mut cfg = self.clone();
        cfg.api_key = api_key;
        cfg.base_url = base_url;
        cfg.embed_base_url = embed_base_url;
        cfg.user_agent = user_agent;
        Ok(cfg)
    }
}

fn validate_base_url(raw: &str, param: &str) -> Result<String, DoodStreamError> {
    let trimmed = raw.trim().trim_end_matches('/');
    let parsed = Url::parse(trimmed).map_err(|_| DoodStreamError::Validation {
        param: param.to_string(),
        message: format!("{param} must be an absolute http or https URL"),
    })?;
    let scheme = parsed.scheme();
    if (scheme != "http" && scheme != "https") || parsed.host_str().is_none() {
        return Err(DoodStreamError::Validation {
            param: param.to_string(),
            message: format!("{param} must be an absolute http or https URL"),
        });
    }
    Ok(trimmed.to_string())
}

impl fmt::Debug for DoodStreamConfig {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        let safe_base = if !self.api_key.is_empty() && self.base_url.contains(&self.api_key) {
            self.base_url.replace(&self.api_key, REDACTED)
        } else {
            self.base_url.clone()
        };
        let safe_embed =
            if !self.api_key.is_empty() && self.embed_base_url.contains(&self.api_key) {
                self.embed_base_url.replace(&self.api_key, REDACTED)
            } else {
                self.embed_base_url.clone()
            };
        f.debug_struct("DoodStreamConfig")
            .field("api_key", &REDACTED)
            .field("base_url", &safe_base)
            .field("embed_base_url", &safe_embed)
            .field("timeout", &self.timeout)
            .field("upload_timeout", &self.upload_timeout)
            .field("retry_policy", &self.retry_policy)
            .field("rate_limiter", &self.rate_limiter.is_some())
            .field("transport", &self.transport.is_some())
            .field("user_agent", &self.user_agent)
            .finish()
    }
}
