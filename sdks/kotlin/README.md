# DoodStream Kotlin Multiplatform SDK

Full Kotlin Multiplatform (`2.5.0`) SDK for the DoodStream API targeting **Android**, **JVM**, **iOS** (`iosArm64`, `iosSimulatorArm64`), and **macOS** (`macosArm64`).

- **Coordinate:** `io.github.msolimanacc:doodstream-sdk-kotlin:1.0.0`
- **Package / Namespace:** `io.github.msolimanacc.doodstream`
- **Engines:** OkHttp on Android/JVM, Darwin (`NSURLSession`) on iOS/macOS via Ktor `3.6.3`
- **Zero `java.io.File` leakage in `commonMain`:** streaming uploads use `kotlinx.io.Source` and `kotlinx.io.files.SystemFileSystem`

## Installation

```kotlin
// Gradle Kotlin DSL (KMP commonMain or JVM/Android)
dependencies {
    implementation("io.github.msolimanacc:doodstream-sdk-kotlin:1.0.0")
}
```

## Quick Start

```kotlin
import io.github.msolimanacc.doodstream.DoodStreamClient
import io.github.msolimanacc.doodstream.domain.DoodStreamConfig
import io.github.msolimanacc.doodstream.domain.EmbedUrlOptions
import io.github.msolimanacc.doodstream.domain.SubtitleTrack
import kotlinx.coroutines.runBlocking

fun main() = runBlocking {
    DoodStreamClient(
        DoodStreamConfig(
            apiKey = System.getenv("DOODSTREAM_API_KEY") ?: error("Missing DOODSTREAM_API_KEY"),
            baseUrl = "https://doodapi.co/api",
            embedBaseUrl = "https://dood.so",
        )
    ).use { client ->
        val account = client.account.getInfo()
        println("${account.email} (unlimited=${account.isStorageUnlimited})")

        val page = client.files.list(page = 1, perPage = 25)
        println("Total files: ${page.resultsTotal}")

        // Streaming upload from path (replayable on 429)
        val uploaded = client.upload.uploadFileFromPath("/path/to/video.mp4", folderId = "0")
        println("Uploaded: ${uploaded.fileCode}")

        // Zero-network embed URL builder
        val embedUrl = client.extras.buildEmbedUrl(
            "https://dood.re/e/${uploaded.fileCode}",
            EmbedUrlOptions(
                posterUrl = "https://cdn.example.com/poster.jpg",
                subtitles = listOf(SubtitleTrack("https://cdn.example.com/en.srt", "English")),
            ),
        )
        println("Embed URL: $embedUrl")
    }
}
```

## Streaming Uploads

- `upload.uploadFileFromPath(path, folderId, contentType)` — streams from disk via `kotlinx.io.files.SystemFileSystem`; replayable on `429`.
- `upload.uploadFile(fileName, folderId, contentType) { openSource() }` — replayable `() -> kotlinx.io.Source` factory; retried on `429` reusing the same `uploadServerUrl`, never retried on `5xx`.
- `upload.uploadFile(source, fileName, folderId, contentType)` — single-use non-replayable `kotlinx.io.Source`; never buffered into RAM and never retried on `429`.

Automatic redirects are disabled (`followRedirects = false`) on all Ktor requests.

## Running Tests

```bash
./gradlew jvmTest testAndroidHostTest
```

On macOS (CI `macos-latest`):

```bash
./gradlew macosArm64Test iosSimulatorArm64Test compileKotlinIosArm64
```
