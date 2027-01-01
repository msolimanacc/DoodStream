//! Idiomatic async Rust 2024 SDK for the DoodStream API.
//!
//! # Quick Start
//! ```no_run
//! # async fn example() -> Result<(), doodstream_sdk::DoodStreamError> {
//! use doodstream_sdk::DoodStreamClient;
//!
//! let client = DoodStreamClient::new("YOUR_API_KEY")?;
//! let info = client.account().get_info().await?;
//! println!("Email: {}, Storage used: {}", info.email, info.storage_used);
//! # Ok(())
//! # }
//! ```

pub mod application;
pub mod client;
pub mod domain;
pub mod infrastructure;

pub use application::{
    AccountService, ExtrasService, FileService, FolderService, RemoteUploadService, UploadService,
};
pub use client::DoodStreamClient;
pub use domain::{
    AccountInfo, AccountStat, AccountStatsOptions, AddRemoteUploadOptions, BoxFuture, ByteStream,
    ClonedFile, CreatedFolder, DmcaItem, DmcaListOptions, DoodStreamConfig, DoodStreamError,
    EmbedUrlOptions, FileImageItem, FileInfoItem, FileListItem, FileListOptions, FileListPage,
    FileStatusItem, FixedRateLimiter, FolderContents, FolderItem, FolderListOptions, HttpResponse,
    HttpTransport, MultipartFilePart, RateLimiter, RemoteUploadActionOptions,
    RemoteUploadActionResult, RemoteUploadAdded, RemoteUploadItem, RemoteUploadSlots,
    ReplayableStreamFactory, ResponseMetadata, RetryPolicy, SubtitleTrack, UploadPayload,
    UploadServer, UploadedFile, DEFAULT_BASE_DELAY, DEFAULT_BASE_URL, DEFAULT_EMBED_BASE_URL,
    DEFAULT_MAX_DELAY, DEFAULT_MAX_RETRIES, DEFAULT_MAX_RETRY_AFTER, DEFAULT_TIMEOUT,
    DEFAULT_UPLOAD_TIMEOUT, DEFAULT_USER_AGENT,
};
