# DoodStream PHP SDK (`msolimanacc/doodstream-sdk`)

PSR-18 PHP SDK for the [DoodStream HTTP API](https://doodstream.com/api-docs) with a Guzzle adapter, strict envelope & shape validation, idempotency-safe retries, API-key redaction, streaming multipart uploads, and zero-network embed extras URL builders.

- **Recommended runtime:** PHP `8.4–8.6` (package constraint `"php": ">=8.3"`)
- **HTTP standard:** PSR-18 (`psr/http-client ^1.0`), PSR-17 (`psr/http-factory ^1.1`), PSR-7 (`psr/http-message ^2.0`)
- **Default adapter:** `guzzlehttp/guzzle` (`^7.19 || ^8.9`)
- **Namespace:** `DoodStream\Sdk`

## Installation

```bash
composer require msolimanacc/doodstream-sdk
```

## Quick Start

```php
<?php

declare(strict_types=1);

use DoodStream\Sdk\Domain\DoodStreamConfig;
use DoodStream\Sdk\Domain\EmbedUrlOptions;
use DoodStream\Sdk\Domain\ListFilesOptions;
use DoodStream\Sdk\Domain\SubtitleTrack;
use DoodStream\Sdk\DoodStreamClient;

$client = new DoodStreamClient(new DoodStreamConfig(
    apiKey: $_ENV['DOODSTREAM_API_KEY'],
    // Optional overrides:
    // baseUrl: 'https://doodapi.co/api',
    // embedBaseUrl: 'https://dood.so',
    // timeoutSeconds: 30.0,
    // uploadTimeoutSeconds: 600.0,
));

$info = $client->account()->getInfo();
$page = $client->files()->list(new ListFilesOptions(page: 1, perPage: 20));
$uploaded = $client->upload()->uploadFileFromPath('/path/to/video.mp4', folderId: '0');

// Zero-network embed extras URL builder
$embedUrl = $client->extras()->buildEmbedUrl(
    $uploaded->fileCode,
    new EmbedUrlOptions(
        posterUrl: 'https://cdn.example.com/poster.jpg',
        subtitles: [new SubtitleTrack('https://cdn.example.com/en.vtt', 'English')],
    ),
);
```

## Services (21 HTTP operations + zero-network extras)

- `$client->account()`: `getInfo()`, `getStats(?int $last, ?string $fromDate, ?string $toDate)`, `getDmcaList(?int $perPage, ?int $page)`
- `$client->upload()`: `getServer()`, `uploadLocalFile($uploadServerUrl, $source, $filename, ?$folderId, ?$contentType)`, `uploadFile(...)`, `uploadFileFromPath($path, ?$folderId, ?$filename, ?$contentType)`, `cloneFile($fileCode, ?$folderId)`
- `$client->remoteUpload()`: `add($remoteUrl, ?AddRemoteUploadOptions $options)`, `list()`, `getStatus($fileCode)`, `getSlots()`, `performActions(RemoteUploadActionOptions $options)`, `restartErrors()`, `clearErrors()`, `clearAll()`, `deleteTransfer($fileCode)`
- `$client->folders()`: `create($name, ?$parentId)`, `rename($folderId, $name)`, `list($folderId = '0', ?bool $onlyFolders = null)`
- `$client->files()`: `list(?ListFilesOptions $options)`, `checkStatus($fileCodes)`, `getInfo($fileCodes)`, `getImages($fileCodes)`, `rename($fileCode, $title)`, `move($fileCode, $folderId)`, `search($searchTerm)`
- `$client->extras()`: `buildRemoteSplashUrl(...)`, `buildRemoteSubtitlesUrl(...)`, `buildRemoteSubtitleJsonUrl(...)`, `buildEmbedUrl(...)`

## Streaming Uploads & Retries

- `uploadLocalFile()` accepts a PSR-7 `StreamInterface`, a PHP stream `resource`, or a `callable(): StreamInterface|resource` factory.
- Non-seekable streams are **never buffered into RAM** and **never retried**.
- Seekable streams, callable factories, and `uploadFileFromPath()` retry on `429` (HTTP or API-level) while **reusing the same `uploadServerUrl`**.
- Transient `5xx` and transport errors are retried **only** on the 13 idempotent read `GET` endpoints — never on the 7 mutating `GET` endpoints or upload `POST`s.
- Automatic redirect following (`allow_redirects => false`) is disabled on the default Guzzle client so `307`/`308` cannot attempt to resend a consumed stream.
- Custom PSR-18 `ClientInterface`, PSR-17 factories, `SleeperInterface`, and optional `RateLimiterInterface` hooks can be injected via `DoodStreamClient` / `DoodStreamConfig`.

## Security & Redaction

- API keys are redacted in `DoodStreamConfig` / `DoodStreamClient` `__debugInfo()` and `__toString()`, query strings (`?key=`, `?api_key=`, bare `?{api_key}`), JSON `"api_key"`/`"key"` fields, and error snippets (redacted *before* truncation).
- `DoodStreamException` always sets `$previous` to `null` so raw transport exceptions (e.g. Guzzle/cURL errors containing URLs with keys) are never attached.
- Multipart filenames escape `\` before `"` and strip CR/LF and control characters; multipart `Content-Type` headers and form field values are sanitized against header injection.

## Testing

```bash
composer install
composer test
```
