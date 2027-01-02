# DoodStreamSDK for Swift (`1.0.0`)

Zero-dependency Swift 6 SDK for the DoodStream API, supporting Apple platforms (iOS 15+, macOS 12+, tvOS 15+, watchOS 9+, visionOS 1+) and Linux (`FoundationNetworking`).

## Features

- **Zero external dependencies** (pure Swift + `Foundation` / `FoundationNetworking`).
- **Swift 6 strict concurrency** (`Sendable` across config, client, services, models, errors, transport protocol, and rate limiter).
- **All 21 HTTP operations** across 6 services (`account`, `upload`, `remoteUpload`, `folders`, `files`, plus pure zero-network `extras`).
- **Strict envelope validation** with full cross-SDK parity (all 7 upstream quirks, override allowlist `{401, 403, 404, 429}`, strict shapes for `account/stats` and `search/videos`).
- **Idempotency-safe retries** (`429` on all 20 GETs + replayable POST uploads; `5xx` only on the 13 idempotent read GETs; `Retry-After` delta-seconds and IMF-fixdate with NaN/Inf/overflow guards).
- **Streaming multipart uploads** assembled in 64 KiB chunks to a temporary file (`URLSession.uploadTask(with:fromFile:)`), cleaned up with `defer`, with redirect following disabled via `NoRedirectDelegate`.
- **Automatic API-key redaction** across `description`, `debugDescription`, JSON keys, query params, bare `?{api_key}`, snippets (redacted before truncation), and errors (no raw `URLError`/`NSError` stored).

## Installation (Swift Package Manager)

```swift
dependencies: [
    .package(url: "https://github.com/msolimanacc/DoodStream.git", from: "1.0.0")
]
```

Or locally from `sdks/swift/`.

## Quick Start

```swift
import DoodStreamSDK
import Foundation

let client = try DoodStreamClient(apiKey: "YOUR_API_KEY")
defer { client.shutdown() }

// Account info
let account = try await client.account.getInfo()
print(account.email, account.balance, account.isStorageUnlimited)

// Streaming upload from disk (replayable on 429)
let uploaded = try await client.upload.uploadFile(
    at: URL(fileURLWithPath: "/path/to/video.mp4"),
    folderId: "0"
)
print(uploaded.fileCode)

// Pure zero-network embed URL builder
let embedURL = try client.extras.buildEmbedUrl(
    fileCodeOrEmbedPath: "https://dood.re/e/\(uploaded.fileCode)",
    options: EmbedUrlOptions(posterUrl: "https://example.com/poster.jpg")
)
```

## Optional Client-Side Rate Limiter

```swift
let config = try DoodStreamConfig(
    apiKey: "YOUR_API_KEY",
    rateLimiter: try FixedRateLimiter(requestsPerSecond: 10.0)
)
let client = DoodStreamClient(config: config)
```

## Running Tests

```bash
swift test
```

Tested on both Linux (`ubuntu-latest`) and Apple (`macos-latest`) via Swift Testing (`import Testing`).
