use std::fmt;
use std::future::Future;
use std::pin::Pin;
use std::sync::Arc;

use futures_util::Stream;

use super::errors::DoodStreamError;

/// Boxed `Send` future alias used by transport and rate limiter traits.
pub type BoxFuture<'a, T> = Pin<Box<dyn Future<Output = T> + Send + 'a>>;

/// Boxed streaming body yielded chunk-by-chunk during multipart uploads.
pub type ByteStream = Pin<Box<dyn Stream<Item = Result<Vec<u8>, std::io::Error>> + Send + 'static>>;

/// Async factory that opens a fresh stream (and optional known byte length) per upload attempt.
pub type ReplayableStreamFactory = Arc<
    dyn Fn() -> BoxFuture<'static, Result<(ByteStream, Option<u64>), DoodStreamError>>
        + Send
        + Sync,
>;

/// Raw HTTP response returned by [`HttpTransport`].
#[derive(Debug, Clone)]
pub struct HttpResponse {
    pub status: u16,
    pub body: Vec<u8>,
    pub retry_after: Option<String>,
}

/// Upload payload source — either one-shot non-replayable or replayable via a factory.
pub enum UploadPayload {
    NonReplayable {
        stream: ByteStream,
        content_length: Option<u64>,
    },
    Replayable(ReplayableStreamFactory),
}

impl fmt::Debug for UploadPayload {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::NonReplayable { content_length, .. } => f
                .debug_struct("NonReplayable")
                .field("content_length", content_length)
                .finish(),
            Self::Replayable(_) => f.debug_struct("Replayable").finish(),
        }
    }
}

/// Multipart file part specification.
#[derive(Debug)]
pub struct MultipartFilePart {
    pub field_name: String,
    pub filename: String,
    pub content_type: Option<String>,
    pub payload: UploadPayload,
}

/// Optional client-side rate limiter invoked before every HTTP attempt inside `RetryTransport`.
pub trait RateLimiter: fmt::Debug + Send + Sync {
    fn acquire(&self) -> BoxFuture<'_, Result<(), DoodStreamError>>;
}

/// Low-level HTTP transport port used by application services and wrapped by `RetryTransport`.
pub trait HttpTransport: fmt::Debug + Send + Sync {
    fn get<'a>(
        &'a self,
        path: &'a str,
        query: &'a [(String, String)],
        idempotent: bool,
    ) -> BoxFuture<'a, Result<HttpResponse, DoodStreamError>>;

    fn post_multipart<'a>(
        &'a self,
        absolute_url: &'a str,
        fields: &'a [(String, String)],
        file_part: MultipartFilePart,
    ) -> BoxFuture<'a, Result<HttpResponse, DoodStreamError>>;
}
