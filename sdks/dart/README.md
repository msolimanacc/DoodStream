# DoodStream Dart / Flutter SDK (`doodstream_sdk`)

Pure-Dart SDK (`sdk: ^3.8.0`, zero `flutter:` dependency) for the [DoodStream API](https://doodstream.com/api-docs) covering all **21 HTTP operations**, **3 zero-network embed extras builders**, strict envelope validation, idempotency-safe retries, API-key redaction, and streaming multipart uploads.

Works identically on **Flutter mobile, desktop, and web**, plus **Dart CLI and server** applications.

## Installation

```yaml
dependencies:
  doodstream_sdk: ^1.0.0
```

Or:

```bash
dart pub add doodstream_sdk
```

## Quick Start

```dart
import 'package:doodstream_sdk/doodstream_sdk.dart';

Future<void> main() async {
  final client = DoodStreamClient(
    DoodStreamConfig(
      apiKey: 'YOUR_API_KEY',
      // Optional overrides:
      // baseUrl: 'https://doodapi.co/api',
      // embedBaseUrl: 'https://dood.so',
      // enableRateLimiter: true, // 10 req/s client-side sliding window
    ),
  );

  try {
    final info = await client.account.getInfo();
    print('${info.email} — used ${info.storageUsed} bytes');

    final files = await client.files.list(page: 1, perPage: 25);
    for (final file in files.files) {
      print('${file.fileCode}: ${file.title} (public=${file.isPublic})');
    }

    // Zero-network embed URL builder (rewrites mirror origins to embedBaseUrl)
    final embedUrl = client.extras.buildEmbedUrl(
      'https://dood.re/e/xxx',
      const EmbedUrlOptions(
        posterUrl: 'https://cdn.example.com/poster.jpg',
        subtitles: [
          SubtitleTrack(fileUrl: 'https://cdn.example.com/en.vtt', label: 'English'),
        ],
      ),
    );
    print(embedUrl);
  } finally {
    client.close();
  }
}
```

## Streaming Uploads (Web-Safe vs. `dart:io`)

The default import (`package:doodstream_sdk/doodstream_sdk.dart`) contains **zero `dart:io` imports** so it compiles cleanly on Flutter Web:

```dart
// Non-replayable single-use stream (never buffered, never retried on 429)
final uploaded = await client.upload.uploadFile(
  byteStream,
  fileName: 'video.mp4',
  folderId: '0',
  contentType: 'video/mp4',
  contentLength: knownByteLength, // optional
);

// Replayable stream factory (retries on 429 reusing the same uploadServerUrl)
final uploadedRetryable = await client.upload.uploadFileReplayable(
  () => openFreshStream(),
  fileName: 'video.mp4',
);
```

On mobile, desktop, CLI, or server, import `package:doodstream_sdk/doodstream_sdk_io.dart` for `dart:io` filesystem streaming:

```dart
import 'package:doodstream_sdk/doodstream_sdk.dart';
import 'package:doodstream_sdk/doodstream_sdk_io.dart';

final uploaded = await uploadFileFromPath(
  client,
  '/path/to/video.mp4',
  folderId: '0',
);
// or via extension:
// final uploaded = await client.upload.uploadFileFromPath('/path/to/video.mp4');
```

## Services (21 HTTP Operations + Extras)

| Service | Operations |
| :--- | :--- |
| `client.account` | `getInfo()`, `getStats({last, fromDate, toDate})`, `getDmcaList({perPage, page})` |
| `client.upload` | `getServer()`, `uploadLocalFile(...)`, `uploadLocalFileReplayable(...)`, `uploadFile(...)`, `uploadFileReplayable(...)`, `cloneFile(fileCode, {folderId})` |
| `client.remoteUpload` | `add(url, {folderId, newTitle})`, `list()`, `getStatus(fileCode)`, `getSlots()`, `performActions(...)`, `restartErrors()`, `clearErrors()`, `clearAll()`, `deleteTransfer(fileCode)` |
| `client.folders` | `create(name, {parentId})`, `rename(folderId, name)`, `list({folderId, onlyFolders})` |
| `client.files` | `list({page, perPage, folderId, created})`, `check(fileCode)`, `checkMany(fileCodes)`, `getInfo(fileCode)`, `getInfoMany(fileCodes)`, `getImages(fileCode)`, `getImagesMany(fileCodes)`, `rename(fileCode, title)`, `move(fileCode, folderId)`, `search(searchTerm)` |
| `client.extras` | `extractFileCode(...)`, `buildRemoteSplashUrl(...)`, `buildRemoteSubtitlesUrl(...)`, `buildRemoteSubtitleJsonUrl(...)`, `buildEmbedUrl(...)` |

## Safety & Parity Guarantees

- **Strict envelope validation:** HTTP 2xx JSON requires valid `status == 200` (int or numeric string); non-2xx (including `3xx`) overridden only for `{401, 403, 404, 429}`; no auth-phrase matching on non-2xx.
- **Idempotency-safe retries:** `429` retried on all 20 GETs and only replayable `POST` uploads; `5xx` retried only on the 13 read GETs; automatic redirects disabled (`followRedirects = false`).
- **`Retry-After` hardening:** Delta-seconds and IMF-fixdate with `NaN`/`Inf`/`-Inf`/negative/non-ASCII/overflow guards and configured `maxRetryAfter` cap propagated to `RateLimitException.retryAfter`.
- **Rate limiter placement:** Optional `RateLimiter` acquired once per attempt inside `RetryingHttpTransport` (works uniformly with custom `http.Client` and custom `HttpTransport`).
- **API-key redaction:** Redacted `toString()` across config, client, services, and transports; JSON `"api_key"`/`"key"`, query params, bare `?{api_key}`, redact-before-truncate snippets, and zero raw transport exceptions attached as cause.
- **RFC 7578 multipart escaping:** Escapes `\` before `"` and strips control chars/CR/LF on filenames, `Content-Type`, and form field values.

## Development

```bash
dart pub get
dart analyze --fatal-infos
dart test
```
