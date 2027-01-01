use std::fmt;
use std::path::{Path, PathBuf};
use std::sync::Arc;
use std::time::Duration;

use futures_util::stream;
use tokio::fs::File;
use tokio::io::AsyncReadExt;

use crate::domain::config::DEFAULT_MAX_RETRY_AFTER;
use crate::domain::errors::DoodStreamError;
use crate::domain::models::{ClonedFile, UploadServer, UploadedFile};
use crate::domain::ports::{
    ByteStream, HttpTransport, MultipartFilePart, ReplayableStreamFactory, UploadPayload,
};
use crate::infrastructure::parsers::{
    parse_cloned_file, parse_upload_server, parse_uploaded_files,
};

use super::{require_non_empty, validate_http_url};

const STREAM_CHUNK_SIZE: usize = 64 * 1024;

/// Service covering upload server discovery, streaming multipart uploads, and file cloning.
#[derive(Clone)]
pub struct UploadService {
    transport: Arc<dyn HttpTransport>,
    api_key: String,
    max_retry_after: Duration,
}

impl UploadService {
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

    /// Calls `GET /upload/server` (idempotent read).
    pub async fn get_upload_server(&self) -> Result<UploadServer, DoodStreamError> {
        let resp = self.transport.get("/upload/server", &[], true).await?;
        parse_upload_server(&resp, &self.api_key, self.max_retry_after)
    }

    fn build_fields(&self, fld_id: Option<&str>) -> Vec<(String, String)> {
        let mut fields = vec![("api_key".to_string(), self.api_key.clone())];
        if let Some(id) = fld_id {
            let trimmed = id.trim();
            if !trimmed.is_empty() {
                fields.push(("fld_id".to_string(), trimmed.to_string()));
            }
        }
        fields
    }

    /// Streams a non-replayable [`ByteStream`] to `upload_server_url`.
    /// Non-replayable streams are NEVER buffered and NEVER retried on `429` or `5xx`.
    pub async fn upload_to_server_stream(
        &self,
        upload_server_url: &str,
        filename: &str,
        stream: ByteStream,
        content_type: Option<&str>,
        fld_id: Option<&str>,
    ) -> Result<Vec<UploadedFile>, DoodStreamError> {
        let clean_url = validate_http_url(upload_server_url, "upload_server_url")?;
        let clean_name = require_non_empty(filename, "filename")?;
        let fields = self.build_fields(fld_id);
        let part = MultipartFilePart {
            field_name: "file".to_string(),
            filename: clean_name,
            content_type: content_type.map(ToString::to_string),
            payload: UploadPayload::NonReplayable {
                stream,
                content_length: None,
            },
        };
        let resp = self
            .transport
            .post_multipart(&clean_url, &fields, part)
            .await?;
        parse_uploaded_files(&resp, &self.api_key, self.max_retry_after)
    }

    /// Streams from a replayable async factory to `upload_server_url`.
    /// On HTTP/API `429`, retries invoke `factory` again while reusing the same `upload_server_url`.
    /// Never retries on `5xx`.
    pub async fn upload_to_server_replayable(
        &self,
        upload_server_url: &str,
        filename: &str,
        factory: ReplayableStreamFactory,
        content_type: Option<&str>,
        fld_id: Option<&str>,
    ) -> Result<Vec<UploadedFile>, DoodStreamError> {
        let clean_url = validate_http_url(upload_server_url, "upload_server_url")?;
        let clean_name = require_non_empty(filename, "filename")?;
        let fields = self.build_fields(fld_id);
        let part = MultipartFilePart {
            field_name: "file".to_string(),
            filename: clean_name,
            content_type: content_type.map(ToString::to_string),
            payload: UploadPayload::Replayable(factory),
        };
        let resp = self
            .transport
            .post_multipart(&clean_url, &fields, part)
            .await?;
        parse_uploaded_files(&resp, &self.api_key, self.max_retry_after)
    }

    /// Discovers an upload server once and streams a non-replayable [`ByteStream`].
    pub async fn upload_file_stream(
        &self,
        filename: &str,
        stream: ByteStream,
        content_type: Option<&str>,
        fld_id: Option<&str>,
    ) -> Result<Vec<UploadedFile>, DoodStreamError> {
        let clean_name = require_non_empty(filename, "filename")?;
        let srv = self.get_upload_server().await?;
        self.upload_to_server_stream(&srv.url, &clean_name, stream, content_type, fld_id)
            .await
    }

    /// Discovers an upload server once and streams from `factory`, reusing that `upload_server_url`
    /// if retried on HTTP/API `429`.
    pub async fn upload_file_replayable(
        &self,
        filename: &str,
        factory: ReplayableStreamFactory,
        content_type: Option<&str>,
        fld_id: Option<&str>,
    ) -> Result<Vec<UploadedFile>, DoodStreamError> {
        let clean_name = require_non_empty(filename, "filename")?;
        let srv = self.get_upload_server().await?;
        self.upload_to_server_replayable(&srv.url, &clean_name, factory, content_type, fld_id)
            .await
    }

    /// Streams a local file from disk without buffering it in RAM.
    /// Replayable on `429` because each attempt re-opens `path` lazily, reusing the same
    /// `upload_server_url` returned by `GET /upload/server`.
    pub async fn upload_file_from_path(
        &self,
        path: impl AsRef<Path>,
        fld_id: Option<&str>,
    ) -> Result<Vec<UploadedFile>, DoodStreamError> {
        let path_buf: PathBuf = path.as_ref().to_path_buf();
        let meta = tokio::fs::metadata(&path_buf)
            .await
            .map_err(|_| DoodStreamError::Validation {
                param: "path".to_string(),
                message: "file does not exist or cannot be accessed".to_string(),
            })?;
        if meta.is_dir() {
            return Err(DoodStreamError::Validation {
                param: "path".to_string(),
                message: "path must point to a file, not a directory".to_string(),
            });
        }
        let filename = path_buf
            .file_name()
            .and_then(|s| s.to_str())
            .map(ToString::to_string)
            .ok_or_else(|| DoodStreamError::Validation {
                param: "path".to_string(),
                message: "path must contain a valid UTF-8 filename".to_string(),
            })?;

        let factory: ReplayableStreamFactory = Arc::new(move || {
            let p = path_buf.clone();
            Box::pin(async move {
                let file = File::open(&p).await.map_err(|_| DoodStreamError::Io {
                    message: "failed to open upload file".to_string(),
                })?;
                let len = file
                    .metadata()
                    .await
                    .ok()
                    .filter(|m| m.is_file())
                    .map(|m| m.len());
                let byte_stream = file_to_byte_stream(file);
                Ok((byte_stream, len))
            })
        });

        self.upload_file_replayable(&filename, factory, None, fld_id)
            .await
    }

    /// Calls `GET /file/clone` (mutating GET — never retried on 5xx).
    pub async fn clone_file(
        &self,
        file_code: &str,
        fld_id: Option<&str>,
    ) -> Result<ClonedFile, DoodStreamError> {
        let clean_code = require_non_empty(file_code, "file_code")?;
        let mut query = vec![("file_code".to_string(), clean_code)];
        if let Some(id) = fld_id {
            let trimmed = id.trim();
            if !trimmed.is_empty() {
                query.push(("fld_id".to_string(), trimmed.to_string()));
            }
        }
        let resp = self.transport.get("/file/clone", &query, false).await?;
        parse_cloned_file(&resp, &self.api_key, self.max_retry_after)
    }
}

fn file_to_byte_stream(file: File) -> ByteStream {
    Box::pin(stream::unfold(Some(file), |state| async move {
        let mut f = state?;
        let mut buf = vec![0u8; STREAM_CHUNK_SIZE];
        match f.read(&mut buf).await {
            Ok(0) => None,
            Ok(n) => {
                buf.truncate(n);
                Some((Ok(buf), Some(f)))
            }
            Err(e) => Some((Err(e), None)),
        }
    }))
}

impl fmt::Debug for UploadService {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("UploadService")
            .field("api_key", &"[REDACTED]")
            .finish()
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use futures_util::StreamExt;

    #[tokio::test]
    async fn file_to_byte_stream_terminates_after_io_error() {
        let dir = File::open(std::env::temp_dir())
            .await
            .expect("open temp dir");
        let mut byte_stream = file_to_byte_stream(dir);
        let first = byte_stream.next().await;
        assert!(matches!(first, Some(Err(_))), "expected EISDIR error, got {first:?}");
        let second = byte_stream.next().await;
        assert!(second.is_none(), "stream must terminate after error, got {second:?}");
    }
}
