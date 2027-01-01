# doodstream-sdk (Rust 2024)

Idiomatic async Rust 2024 Edition SDK for the DoodStream API (`doodstream-sdk` v`1.0.0`, MSRV `1.85`).

## Features

- All **21 DoodStream HTTP endpoints** across 6 services (`account`, `upload`, `remote_upload`, `folders`, `files`, `extras`).
- Strict envelope validation and normalization for all known upstream API quirks (`premim_expire`, string-or-int status, `"unlimited"` storage, string booleans, `public` -> `is_public`, empty-object/doc-string fallbacks, non-JSON CDN HTML errors).
- Zero-RAM streaming multipart uploads via `reqwest::Body::wrap_stream`:
  - `upload_file_from_path`: streams from disk lazily and retries `429` reusing the same `uploadServerUrl`.
  - `upload_file_stream` / `upload_to_server_stream`: one-shot non-replayable streams (never buffered, never retried, redirects disabled).
  - `upload_file_replayable` / `upload_to_server_replayable`: async factory streams supporting `429` retries while reusing the same `uploadServerUrl`.
- Idempotency-safe retry matrix: `429` retried on all 20 GETs + replayable upload POSTs; transient `5xx` retried only on the 13 idempotent read GETs (never on the 7 mutating GETs or upload POSTs).
- Hardened `Retry-After` parsing (seconds with `NaN`/`Inf`/negative/overflow guards + HTTP-date).
- Strict API-key redaction in `Debug`, `Display`, error snippets (redacted before truncation), query/bare URLs, JSON payloads, and `reqwest::Error::without_url()`.
- Optional client-side rate limiter hook (`10 req/s` via `.with_default_rate_limiter()`, disabled by default).

## Quick Start

```rust
use doodstream_sdk::{DoodStreamClient, DoodStreamConfig, FileListOptions};

#[tokio::main]
async fn main() -> Result<(), doodstream_sdk::DoodStreamError> {
    let client = DoodStreamClient::from_config(
        DoodStreamConfig::new("YOUR_API_KEY")
            .with_default_rate_limiter(),
    )?;

    let info = client.account().get_info().await?;
    println!("Account: {} (unlimited={})", info.email, info.is_storage_unlimited);

    let files = client
        .files()
        .list(Some(FileListOptions {
            page: Some(1),
            per_page: Some(50),
            ..Default::default()
        }))
        .await?;
    println!("Found {} files", files.files.len());

    let uploaded = client
        .upload()
        .upload_file_from_path("/path/to/video.mp4", Some("0"))
        .await?;
    println!("Uploaded: {}", uploaded[0].file_code);

    let embed = client
        .extras()
        .build_remote_splash_url(&uploaded[0].file_code, "https://example.com/poster.jpg")?;
    println!("Embed URL: {embed}");

    Ok(())
}
```

## Development

```bash
cargo clippy --manifest-path sdks/rust/Cargo.toml --all-targets -- -D warnings
cargo test --manifest-path sdks/rust/Cargo.toml
```
