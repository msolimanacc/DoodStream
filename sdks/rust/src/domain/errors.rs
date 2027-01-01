use std::time::Duration;

/// Error type returned by all `doodstream-sdk` operations.
///
/// Transport errors never retain raw `reqwest::Error` values as `#[source]`,
/// ensuring unredacted URLs or API keys cannot leak via `Display` or `Debug`.
#[derive(Debug, Clone, thiserror::Error)]
pub enum DoodStreamError {
    #[error("validation error on `{param}`: {message}")]
    Validation { param: String, message: String },

    #[error("authentication error (status {status}): {message}")]
    Authentication {
        status: u16,
        message: String,
        server_time: Option<String>,
        snippet: Option<String>,
    },

    #[error("rate limit error (status {status}): {message}")]
    RateLimit {
        status: u16,
        message: String,
        retry_after: Option<Duration>,
        server_time: Option<String>,
        snippet: Option<String>,
    },

    #[error("not found error (status {status}): {message}")]
    NotFound {
        status: u16,
        message: String,
        server_time: Option<String>,
        snippet: Option<String>,
    },

    #[error("API error (status {status}): {message}")]
    Api {
        status: u16,
        message: String,
        server_time: Option<String>,
        snippet: Option<String>,
    },

    #[error("network error: {message}")]
    Network { message: String, is_timeout: bool },

    #[error("IO error: {message}")]
    Io { message: String },
}

impl DoodStreamError {
    pub fn status(&self) -> Option<u16> {
        match self {
            Self::Authentication { status, .. }
            | Self::RateLimit { status, .. }
            | Self::NotFound { status, .. }
            | Self::Api { status, .. } => Some(*status),
            Self::Validation { .. } | Self::Network { .. } | Self::Io { .. } => None,
        }
    }

    pub fn retry_after(&self) -> Option<Duration> {
        match self {
            Self::RateLimit { retry_after, .. } => *retry_after,
            _ => None,
        }
    }

    pub fn server_time(&self) -> Option<&str> {
        match self {
            Self::Authentication { server_time, .. }
            | Self::RateLimit { server_time, .. }
            | Self::NotFound { server_time, .. }
            | Self::Api { server_time, .. } => server_time.as_deref(),
            Self::Validation { .. } | Self::Network { .. } | Self::Io { .. } => None,
        }
    }

    pub fn is_timeout(&self) -> bool {
        matches!(self, Self::Network { is_timeout: true, .. })
    }
}
