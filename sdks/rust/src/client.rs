use std::fmt;
use std::sync::Arc;

use crate::application::{
    AccountService, ExtrasService, FileService, FolderService, RemoteUploadService, UploadService,
};
use crate::domain::config::DoodStreamConfig;
use crate::domain::errors::DoodStreamError;
use crate::domain::ports::HttpTransport;
use crate::infrastructure::http_transport::ReqwestHttpTransport;
use crate::infrastructure::retry_transport::RetryTransport;

/// Async Rust client for the DoodStream API.
///
/// Exposes all 6 services via `.account()`, `.upload()`, `.remote_upload()`,
/// `.folders()`, `.files()`, and `.extras()`.
///
/// The `Debug` implementation always redacts `api_key`.
#[derive(Clone)]
pub struct DoodStreamClient {
    config: DoodStreamConfig,
    account: AccountService,
    upload: UploadService,
    remote_upload: RemoteUploadService,
    folders: FolderService,
    files: FileService,
    extras: ExtrasService,
}

impl DoodStreamClient {
    /// Creates a client using default settings for the supplied API key.
    pub fn new(api_key: impl Into<String>) -> Result<Self, DoodStreamError> {
        Self::from_config(DoodStreamConfig::new(api_key))
    }

    /// Creates a client from a validated [`DoodStreamConfig`].
    ///
    /// Both default `reqwest` transport and custom [`HttpTransport`] implementations
    /// are wrapped inside [`RetryTransport`] so rate limiting and retry policies
    /// apply consistently around every attempt without double-acquiring.
    pub fn from_config(config: DoodStreamConfig) -> Result<Self, DoodStreamError> {
        let cfg = config.normalized()?;

        let base_transport: Arc<dyn HttpTransport> = match cfg.transport.clone() {
            Some(custom) => custom,
            None => Arc::new(ReqwestHttpTransport::new(&cfg)?),
        };

        let transport: Arc<dyn HttpTransport> = Arc::new(RetryTransport::new(
            base_transport,
            cfg.retry_policy.clone(),
            cfg.rate_limiter.clone(),
            cfg.api_key.clone(),
            cfg.rng.clone(),
        ));

        let max_ra = cfg.retry_policy.max_retry_after;
        let account = AccountService::new(transport.clone(), cfg.api_key.clone())
            .with_max_retry_after(max_ra);
        let upload = UploadService::new(transport.clone(), cfg.api_key.clone())
            .with_max_retry_after(max_ra);
        let remote_upload = RemoteUploadService::new(transport.clone(), cfg.api_key.clone())
            .with_max_retry_after(max_ra);
        let folders = FolderService::new(transport.clone(), cfg.api_key.clone())
            .with_max_retry_after(max_ra);
        let files =
            FileService::new(transport, cfg.api_key.clone()).with_max_retry_after(max_ra);
        let extras = ExtrasService::new(&cfg.embed_base_url);

        Ok(Self {
            config: cfg,
            account,
            upload,
            remote_upload,
            folders,
            files,
            extras,
        })
    }

    pub fn account(&self) -> &AccountService {
        &self.account
    }

    pub fn upload(&self) -> &UploadService {
        &self.upload
    }

    pub fn remote_upload(&self) -> &RemoteUploadService {
        &self.remote_upload
    }

    pub fn folders(&self) -> &FolderService {
        &self.folders
    }

    pub fn files(&self) -> &FileService {
        &self.files
    }

    pub fn extras(&self) -> &ExtrasService {
        &self.extras
    }
}

impl fmt::Debug for DoodStreamClient {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("DoodStreamClient")
            .field("config", &self.config)
            .finish()
    }
}
