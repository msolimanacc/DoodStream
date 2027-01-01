# DoodStream.Sdk (.NET 10 LTS)

Clean-architecture C# SDK for the [DoodStream API](https://doodstream.com/api-docs), targeting `.NET 10 LTS` (`net10.0`) with zero `Newtonsoft.Json` dependencies (`System.Text.Json` + `Microsoft.Extensions.Http` `10.0.16`).

## Features

- Complete coverage of all **21 DoodStream HTTP operations** across `Account`, `Upload`, `RemoteUpload`, `Folders`, and `Files`.
- Pure, zero-network `Extras` URL builders (`BuildRemoteSplashUrl`, `BuildRemoteSubtitlesUrl`, `BuildRemoteSubtitleJsonUrl`, `BuildEmbedUrl`) normalizing bare file codes, `/e/{code}`, and mirror embed URLs to your configured `EmbedBaseUrl`.
- **Streaming multipart uploads** via `StreamContent` (never buffers files into RAM).
- **Idempotency-safe retries**:
  - HTTP `429` and API-level `"429"` are retried across all GET endpoints and replayable upload sources (file paths and `Func<Stream>`), reusing the same dynamic upload server URL.
  - Non-seekable single-use `Stream` uploads are never buffered or retried.
  - Transient `5xx` errors are retried only on idempotent read endpoints.
  - Honors `Retry-After` (seconds or HTTP-date) with exponential backoff + jitter (`maxRetries = 3`, `baseDelay = 500ms`).
- **Automatic quirk normalization**: string-or-int `status`, numeric-or-string `int64`, `bool`/`"true"`/`1`/`0`, `storage_left` (bytes or `"unlimited"`), `premim_expire`/`premium_expire`, `file_code`/`filecode`, `fld_id`/`folder_id`, `protected_dl`/`protected_download`, `public` → `IsPublic`, `account/stats` `{}` → `[]`, missing `files` on `folder/list` → `[]`, and polymorphic `search/videos` results.
- **API key redaction** across `DoodStreamConfig.ToString()`, exception messages, and truncated non-JSON CDN error snippets.
- **Dependency injection** support via `services.AddDoodStream(...)` backed by `IHttpClientFactory`.
- Optional client-side rate-limiter hook (`DoodStreamConfig.RateLimiter`, disabled by default).

## Installation

```bash
dotnet add package DoodStream.Sdk --version 1.0.0
```

## Quick Start

```csharp
using DoodStream.Sdk;
using DoodStream.Sdk.Domain;

using var client = new DoodStreamClient(new DoodStreamConfig("YOUR_API_KEY"));

var account = await client.Account.GetInfoAsync();
Console.WriteLine($"{account.Email} — unlimited: {account.IsStorageUnlimited}");

// Streaming upload from disk (retries 429 reusing the same upload server)
var uploaded = await client.Upload.UploadFileAsync("/path/to/video.mp4", folderId: "0");
Console.WriteLine(uploaded[0].FileCode);

// Zero-network embed extras
var embedUrl = client.Extras.BuildEmbedUrl(
    uploaded[0].FileCode,
    new EmbedUrlOptions(
        PosterUrl: "https://example.com/poster.jpg",
        Subtitles: [new SubtitleTrack("https://example.com/en.vtt", "English")]));
```

## Dependency Injection

```csharp
services.AddDoodStream(config =>
{
    config.ApiKey = builder.Configuration["DoodStream:ApiKey"]!;
    config.BaseUrl = "https://doodapi.co/api";
    config.EmbedBaseUrl = "https://dood.so";
});
```

## Running Tests

```bash
dotnet test sdks/csharp/DoodStream.Sdk.sln -c Release
```
