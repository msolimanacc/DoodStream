# DoodStream Java SDK

Official Java **21/25 LTS** SDK for the DoodStream API (`io.github.msolimanacc:doodstream-sdk:1.0.0`), built with **Jackson 3** (`tools.jackson.core:jackson-databind:3.1.10`) and zero-RAM-buffering streaming uploads via `java.net.http.HttpClient`.

## Requirements

- Java 21 LTS or Java 25 LTS
- Maven 3.9+ (or Gradle 8/9)

## Installation

### Maven

```xml
<dependency>
    <groupId>io.github.msolimanacc</groupId>
    <artifactId>doodstream-sdk</artifactId>
    <version>1.0.0</version>
</dependency>
```

### Gradle (Kotlin DSL)

```kotlin
dependencies {
    implementation("io.github.msolimanacc:doodstream-sdk:1.0.0")
}
```

## Quick Start

```java
import io.github.msolimanacc.doodstream.DoodStreamClient;
import io.github.msolimanacc.doodstream.domain.*;

try (DoodStreamClient client = new DoodStreamClient(System.getenv("DOODSTREAM_API_KEY"))) {
    AccountInfo info = client.account().getInfo();
    System.out.println(info.email() + " balance=" + info.balance());

    FileListPage page = client.files().list(new ListFilesOptions(1, 50, "0", null));
    page.files().forEach(file -> System.out.println(file.fileCode() + " -> " + file.title()));
}
```

## Configuration

```java
DoodStreamConfig config = DoodStreamConfig.builder(apiKey)
        .baseUrl("https://doodapi.co/api")
        .embedBaseUrl("https://dood.so")
        .requestTimeout(Duration.ofSeconds(30))
        .uploadTimeout(Duration.ofMinutes(10))
        .retryPolicy(RetryPolicy.DEFAULT) // 3 retries, 500ms base, 30s max, 0.2 jitter
        .rateLimiter(RateLimiter.fixedRate(10.0)) // optional; disabled by default
        .build();

try (DoodStreamClient client = new DoodStreamClient(config)) {
    // ...
}
```

Injectable `httpClient(HttpClient)`, `httpTransport(HttpTransport)`, and `sleeper(Sleeper)` hooks are available for custom networking and deterministic tests.

`DoodStreamConfig.toString()` and every SDK exception message always redact API keys as `[REDACTED]`, and raw underlying transport exceptions are never attached as `cause`.

## Streaming Uploads

Uploads stream directly through `java.net.http.HttpRequest.BodyPublishers.concat(...)` without buffering whole files in memory:

```java
// Replayable file path (retried on HTTP/API 429 reusing the same uploadServerUrl)
List<UploadedFile> fromDisk = client.upload().uploadFile(Path.of("video.mp4"), "0");

// Replayable stream factory (retried on HTTP/API 429 reusing the same uploadServerUrl)
List<UploadedFile> fromFactory = client.upload().uploadFile(
        () -> openVideoStream(),
        "video.mp4",
        "0"
);

// Non-replayable InputStream (never buffered, never retried on 429)
List<UploadedFile> fromStream = client.upload().uploadFile(inputStream, "video.mp4", "0");
```

## Services Overview

- `client.account()` — `getInfo()`, `getStats()`, `getStats(AccountStatsOptions)`, `getDmcaList()`, `getDmcaList(PaginationOptions)`
- `client.upload()` — `getUploadServer()`, `uploadLocalFile(String, MultipartFilePart, String)`, `cloneFile(String)`, `cloneFile(String, String)`, `uploadFile(Path)`, `uploadFile(Path, String)`, `uploadFile(InputStream, String, String)`, `uploadFile(Supplier<InputStream>, String, String)`
- `client.remoteUpload()` — `add(String)`, `add(String, AddRemoteUploadOptions)`, `list()`, `getStatus(String)`, `getSlots()`, `performActions(RemoteUploadActionOptions)`, `restartErrors()`, `clearErrors()`, `clearAll()`, `deleteTransfer(String)`
- `client.folders()` — `create(String)`, `create(String, String)`, `rename(String, String)`, `list()`, `list(String)`, `list(String, Boolean)`
- `client.files()` — `list()`, `list(ListFilesOptions)`, `checkStatus(String | List<String>)`, `getInfo(String | List<String>)`, `getImages(String | List<String>)`, `rename(String, String)`, `move(String, String)`, `search(String)`
- `client.extras()` — zero-network `buildRemoteSplashUrl(String, String)`, `buildRemoteSubtitlesUrl(String, List<SubtitleTrack>)`, `buildRemoteSubtitleJsonUrl(String, String)`, `buildEmbedUrl(String, EmbedUrlOptions)`

## Retry Policy & Idempotency Matrix

- **HTTP `429` & API-level `429`:** retried on all 20 GET operations and only replayable upload sources (`Path`, `Supplier<InputStream>`).
- **Transient `5xx` (`500`, `502`, `503`, `504`):** retried only on the 13 idempotent read GETs, never on the 7 mutating GETs (`folder/create`, `folder/rename`, `file/rename`, `file/move`, `file/clone`, `upload/url`, `urlupload/actions`) or `POST` uploads.
- **`Retry-After`:** supports delta-seconds and RFC 1123 HTTP-dates with guards against `NaN`, `Infinity`, `-Infinity`, negative durations, and overflow.

## Development

```bash
mvn -f sdks/java/pom.xml test
```
