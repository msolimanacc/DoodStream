# Milestone 4: Native Mobile SDKs (Kotlin Full KMP, Swift 6.4, Dart/Flutter) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Ship the final three production-grade, clean-architecture native mobile & cross-platform SDKs (`io.github.msolimanacc:doodstream-sdk-kotlin` Full KMP for Android/JVM/Apple Darwin, `DoodStreamSDK` for Swift 6.4 on Apple platforms & Linux, and `doodstream_sdk` pure Dart/Flutter), wire the remaining 63 Scalar code snippets into `spec/openapi.yaml` (273 total across 13 languages), complete `.github/workflows/ci-sdks.yml` (adding `macos-latest` runners for Kotlin Apple Darwin and Swift Apple platforms), and finalize root `README.md`.

**Architecture:** Identical hexagonal Clean Architecture (`Application/Services` → `Domain` ← `Infrastructure/Transport`, wired by `DoodStreamClient` composition root), passing an offline contract suite loading all 33 canonical fixtures from `spec/fixtures/`, and incorporating every cross-SDK parity rule hardened in Milestones 2 and 3.

**Tech Stack:** Kotlin `2.5.0` Full KMP (Gradle `9.8.1`, AGP `9.5.3` with `com.android.kotlin.multiplatform.library` using non-deprecated `android {}` DSL, `minSdk 24`, `compileSdk 37` [local fallback note below], Ktor Client `3.6.3`, `kotlinx.serialization 1.13.0`, `kotlinx.coroutines 1.11.0`, `kotlinx-io`, `kotlin-test`), Swift `6.4.4` (`swift-tools-version: 6.0`, zero external deps, `Foundation` + `#if canImport(FoundationNetworking)`, `Sendable` strict concurrency, Swift Testing), Dart `3.14` / Flutter `3.50` (`sdk: ^3.8.0`, zero `flutter:` dependency, `http ^1.7.0`, `test`, `lints`).

**Spec:** `docs/superpowers/specs/2027-01-01-doodstream-sdk-design.md`

## Global Constraints

- Default `baseUrl`: `"https://doodapi.co/api"` (trailing slash stripped); default `embedBaseUrl`: `"https://dood.so"` (trailing slash stripped); default timeouts: `30s` standard API / `10m` upload; default retry policy: `maxRetries = 3`, `baseDelay = 500ms` + exponential backoff + jitter, honoring `Retry-After` (seconds with NaN/Inf/overflow guards OR HTTP-date; configured `maxRetryAfter` / `maxDelay` propagated cleanly to `RateLimitError`); optional client-side 10 req/s rate-limiter hook disabled by default (invoked once per attempt inside `RetryTransport` so custom transports are also rate-limited without double-acquiring).
- Exact return contract: every one of the 21 HTTP service methods returns its unwrapped normalized model `T` directly (envelope metadata `msg`, `status`, `server_time` is verified on every call and surfaced on `ApiError` and `RemoteUploadActionResult`).
- Exact 21 HTTP operations across 6 services:
  - `AccountService` (3): `GET /account/info`, `GET /account/stats` (`last?`, `from_date?`, `to_date?`), `GET /dmca/list` (`per_page?`, `page?`)
  - `UploadService` (3 + high-level helper): `GET /upload/server`, `POST {uploadServerUrl}?{api_key}` (multipart `api_key`, `file`, optional `fld_id`), `GET /file/clone` (`file_code`, `fld_id?`), plus `uploadFile(...)` chaining steps 4 + 5
  - `RemoteUploadService` (5 + convenience helpers): `GET /upload/url`, `GET /urlupload/list`, `GET /urlupload/status`, `GET /urlupload/slots`, `GET /urlupload/actions` (`restartErrors`, `clearErrors`, `clearAll`, `deleteTransfer`, `performActions`)
  - `FolderService` (3): `GET /folder/create`, `GET /folder/rename`, `GET /folder/list` (`fld_id` default `"0"`, `only_folders?` bool → `0|1`)
  - `FileService` (7): `GET /file/list` (`page?`, `per_page?` `1..200`, `fld_id?`, `created?`), `GET /file/check` (single or list joined with `,`), `GET /file/info` (single or list joined with `,`), `GET /file/image` (single or list joined with `,`), `GET /file/rename`, `GET /file/move` (`fld_id` `"0"` for root), `GET /search/videos`
- Strict envelope validation (Milestones 2 & 3 parity rules):
  - HTTP 2xx JSON responses MUST contain a valid `status == 200` (int or numeric string).
  - If `status` is missing/`null` on HTTP 2xx, throw `AuthenticationError` when `msg` matches ONLY the 3 canonical phrases (`"invalid key"`, `"invalid api key"`, `"wrong auth"`, case-insensitive), else `ApiError` with redacted snippet. Do NOT run auth-phrase matching on non-2xx statuses (`404`/`500` mentioning `"forbidden"` stay `NotFoundError`/`ApiError`).
  - ALL non-2xx HTTP statuses (including `3xx`) are treated as non-2xx; overridden by envelope `status` ONLY when envelope `status` ∈ `{401, 403, 404, 429}`.
  - Non-2xx JSON responses with envelope `status == 429` are ALSO retried as rate limits (aligned with the override allowlist).
  - Non-JSON error mapping: `401`/`403` → `AuthenticationError`, `404` → `NotFoundError`, `429` → `RateLimitError`, HTML CDN `502` and other non-JSON errors → `ApiError` with HTTP status + redacted truncated snippet (redacted *before* truncation).
- All 7 upstream quirks + strict shape validation:
  1. String-or-int envelope `status`.
  2. Non-200 API `status` inside HTTP 200 mapped to `AuthenticationError` (`401`/`403`), `RateLimitError` (`429`), `NotFoundError` (`404`), `ApiError` (other).
  3. `account/stats`: only `null`/missing or empty `{}` → `[]` (arbitrary non-empty objects or strings throw `ApiError`).
  4. `account/info`: `premim_expire` falls back to `premium_expire` when missing OR empty `""`; `storage_left` maps to nullable `int64` + `isStorageUnlimited: bool`.
  5. String booleans `"true"`/`"false"` (case-insensitive) and JSON booleans → native `bool`.
  6. Reserved keyword `"public"` → `isPublic` / `is_public` (idiomatic per language).
  7. `search/videos`: only `null`/missing, `""`, `"true"`, `"false"` (case-insensitive, trimmed), or empty `{}` → `[]` (arbitrary non-empty strings or non-empty objects throw `ApiError` with exact-key redaction).
  - Plus: list parsers (`dmca/list`, `urlupload/list`, `urlupload/status`, `file/check`, `file/info`, `file/image`) allow only array or `null`/missing → `[]`; `folder/list` omitted/`null` `files`/`folders` → `[]`.
- Exact scalar type rules: IDs/codes = `string` (accepting `file_code`/`filecode`, `fld_id`/`folder_id`, `protected_dl`/`protected_download`); counts/sizes/durations/slots = `int64` (parsed from int or numeric string); flags (`canplay`, `public`) = `bool`; monetary (`balance`, `profit_views`, `profit_total`) = exact decimal `string`; timezone-less timestamps = `string` (nullable when `""`); `created` filter validates `"YYYY-MM-DD HH:MM:SS"` strict calendar date/time (no month 13 / Feb 30 / hour 24) or non-negative integer minutes ago.
- Idempotency-safe retry matrix: `429` (HTTP or API-level) retried on ALL 20 GETs and ONLY replayable `POST {uploadServerUrl}` sources (file path or stream factory, reusing the same `uploadServerUrl`, NEVER buffering non-seekable streams into RAM). Transient `5xx` retried ONLY on the 13 idempotent read GETs, NEVER on the 7 mutating GETs or `POST {uploadServerUrl}`. Disable automatic redirect-following on non-replayable `POST` uploads so `307`/`308` cannot resend a consumed stream.
- Strict API-key redaction across config/client/service `toString`/`description`/`debugDescription`, query params, bare `?{api_key}` (preserving `&` delimiter and NOT mangling `?page=1` or `?key=[REDACTED]`), JSON `"api_key"`/`"key"` (preserving closing quote), snippets (redacted before truncation), and wrapped errors (NEVER attach raw unredacted underlying transport exceptions/causes).
- Multipart escaping & sanitization: escape `\` before `"` and strip ASCII control chars / CR / LF on filenames; strip ASCII control chars / CR / LF on `Content-Type` headers and strip CR / LF on form values.
- Pure zero-network `ExtrasService` (`buildRemoteSplashUrl`, `buildRemoteSubtitlesUrl`, `buildRemoteSubtitleJsonUrl`, `buildEmbedUrl`): check internal whitespace on trimmed raw input BEFORE URI parsing, reject `?query` / `#fragment` (even empty trailing `?`/`#`), reject extra segments / non-`/e/` absolute URLs (e.g. `https://dood.re/d/abc123`), path-escape `code`, rewrite mirror origins to `embedBaseUrl`, throw `ValidationError` if both `subtitles` and `subtitleJsonUrl` are supplied.
- Initial version `1.0.0` across all 3 SDKs. Do NOT commit build/cache artifacts (`.gradle/`, `build/`, `local.properties`, `.build/`, `.swiftpm/`, `.dart_tool/`, `pubspec.lock`).
- Local sandbox vs Jan 2027 CI matrix:
  - **Kotlin (Full KMP):** local JDK `21.0.13`, `gradle 8.8`, `/opt/android-sdk` (`android-34`, `android-35`, `android-36`; `build-tools 33.0.2–35.0.0`). Use Gradle wrapper `9.8.1` (compatible with Kotlin `2.5.0` [`8.14–9.8.1`] and AGP `9.5.3` [`>=9.6.0`]) — runs `jvmTest` and `testAndroidHostTest` locally if network allows downloading wrapper + deps + platform 37 (or `compileSdk = 36` if platform 37 is unavailable); CI runs JVM + Android on `ubuntu-latest` and Apple Darwin (`macosArm64Test`, `iosSimulatorArm64Test`, `compileKotlinIosArm64`) on `macos-latest`.
  - **Swift `6.4`:** NOT installed in this VM (Spec §8.3). Perform thorough static syntax/concurrency/fixture/API audit locally; live `swift test` runs on BOTH `ubuntu-latest` (Linux) and `macos-latest` (Apple) in `.github/workflows/ci-sdks.yml`.
  - **Dart / Flutter:** local **Dart `3.14.0` / Flutter `3.50.0`** preinstalled at `/opt/flutter/bin/dart` — runs full `dart pub get && dart analyze --fatal-infos && dart test` natively in this VM; CI verifies on `ubuntu-latest`.

## Review Focus

1. **Cross-SDK envelope/status, non-JSON `401`/`403`/`404`, and `Retry-After` parity** (no auth-phrase over-matching, no HTTP `429` downgraded by body `500`, non-2xx body `429` retryable, NaN/Inf/non-ASCII/overflow guards). *(Pinned by contract & retry tests in Tasks 1–3.)*
2. **KMP target purity & AGP 9.5+ DSL** (`commonMain` has zero `java.io.File` / JVM-only leakage; uses `com.android.kotlin.multiplatform.library` + non-deprecated `android {}` block, NOT `androidLibrary {}` or `com.android.library`). *(Pinned by Task 1 build files & review.)*
3. **Swift 6 strict concurrency & Linux portability** (`Sendable` conformance across all public types, `#if canImport(FoundationNetworking)`, no unguarded Apple-only APIs, zero external deps). *(Pinned by Task 2 static audit & dual-OS CI.)*
4. **Dart Web compatibility & streaming upload safety** (zero unconditional `dart:io` imports in `lib/doodstream_sdk.dart`, non-seekable streams never buffered or retried on `429`, replayable factory reuses `uploadServerUrl`). *(Pinned by Task 3 `dart analyze --fatal-infos` & tests.)*
5. **Broken Scalar `$ref` paths across all 273 snippets (`shell` + 12 SDKs) or CI YAML errors (`macos-latest` + quoted `"on":`).** *(Pinned by `test_openapi.py`, `test_scalar_docs.py`, and `test_workflows.py` in Tasks 4–5.)*

---

## File Structure

- `sdks/kotlin/` — `settings.gradle.kts`, `build.gradle.kts`, `gradle.properties`, `gradle/libs.versions.toml`, `gradle/wrapper/`, `gradlew`, `gradlew.bat`, `.gitignore`, `README.md`, `src/commonMain/kotlin/io/github/msolimanacc/doodstream/{domain,infrastructure,application}/`, `src/commonMain/kotlin/io/github/msolimanacc/doodstream/DoodStreamClient.kt`, `src/{androidMain,jvmMain,appleMain}/kotlin/.../`, `src/commonTest/kotlin/.../`.
- `sdks/swift/` — `Package.swift`, `.gitignore`, `README.md`, `Sources/DoodStreamSDK/{Domain,Infrastructure,Application}/`, `Sources/DoodStreamSDK/DoodStreamClient.swift`, `Tests/DoodStreamSDKTests/{ContractTests,RetryAndRedactionTests,UploadStreamingTests,ExtrasAndValidationTests}.swift`.
- `sdks/dart/` — `pubspec.yaml`, `analysis_options.yaml`, `.gitignore`, `README.md`, `lib/doodstream_sdk.dart`, `lib/doodstream_sdk_io.dart`, `lib/src/{domain,infrastructure,application}/`, `lib/src/doodstream_client.dart`, `test/{contract_test,retry_redaction_test,upload_streaming_test,extras_validation_test}.dart`.
- `spec/snippets/{kotlin,swift,dart}/<operationId>.{kt,swift,dart}` (63 files) + updated `spec/openapi.yaml`, `spec/snippets/README.md`, `spec/tests/test_openapi.py`, `spec/tests/test_scalar_docs.py`.
- `.github/workflows/ci-sdks.yml`, `spec/tests/test_workflows.py`, and root `README.md`.

---

### Task 1: Kotlin Full KMP SDK (`sdks/kotlin/`, `io.github.msolimanacc:doodstream-sdk-kotlin`)

**Files:**
- Create: `sdks/kotlin/settings.gradle.kts`, `sdks/kotlin/build.gradle.kts`, `sdks/kotlin/gradle.properties`, `sdks/kotlin/gradle/libs.versions.toml`, `sdks/kotlin/gradle/wrapper/*`, `sdks/kotlin/gradlew`, `sdks/kotlin/gradlew.bat`, `sdks/kotlin/.gitignore`, `sdks/kotlin/README.md`
- Create: `sdks/kotlin/src/commonMain/kotlin/io/github/msolimanacc/doodstream/domain/*.kt` (`DoodStreamConfig`, `RetryPolicy`, `DoodStreamException` + subclasses, `@Serializable` / immutable `data class` models, `HttpTransport`, `RateLimiter`, `Sleeper`)
- Create: `sdks/kotlin/src/commonMain/kotlin/io/github/msolimanacc/doodstream/infrastructure/*.kt` (`ApiKeyRedactor`, `DoodStreamJson`, `KtorHttpTransport`, `RetryingHttpTransport`, `MultipartBuilder`, `expect fun createDefaultHttpEngine()`)
- Create: `sdks/kotlin/src/commonMain/kotlin/io/github/msolimanacc/doodstream/application/*.kt` (`AccountService`, `UploadService`, `RemoteUploadService`, `FolderService`, `FileService`, `ExtrasService`, `Validation`)
- Create: `sdks/kotlin/src/commonMain/kotlin/io/github/msolimanacc/doodstream/DoodStreamClient.kt`
- Create: `sdks/kotlin/src/androidMain/kotlin/.../` (`actual` OkHttp engine), `src/jvmMain/kotlin/.../` (`actual` OkHttp engine), `src/appleMain/kotlin/.../` (`actual` Darwin engine)
- Test: `sdks/kotlin/src/commonTest/kotlin/io/github/msolimanacc/doodstream/{ContractTest,RetryAndRedactionTest,UploadStreamingTest,ExtrasAndValidationTest}.kt` (loading all 33 fixtures from `../../spec/fixtures/` via `kotlinx.io` or platform `expect fun readFixture(name: String): String` so `commonTest` runs on JVM, Android host, and Apple Darwin!)

**Interfaces:**
- Consumes: Canonical 33 fixtures from `../../spec/fixtures/`.
- Produces (`io.github.msolimanacc:doodstream-sdk-kotlin` v`1.0.0`, Kotlin `2.5.0`, AGP `9.5.3`, Ktor `3.6.3`, `kotlinx.serialization`, `kotlinx.coroutines`, `kotlinx.io`):
  - Full KMP targets: `android` (`com.android.kotlin.multiplatform.library`, non-deprecated `android { namespace = "io.github.msolimanacc.doodstream"; compileSdk = 37 /* verify local SDK 36 vs 37 */; minSdk = 24; withHostTest {} }`), `jvm()`, `iosArm64()`, `iosSimulatorArm64()`, `macosArm64()`.
  - `DoodStreamClient(config: DoodStreamConfig)` / `DoodStreamClient(apiKey: String)` (`AutoCloseable` / `close()`) exposing `account`, `upload`, `remoteUpload`, `folders`, `files`, `extras`.
  - Zero `java.io.File` leakage in `commonMain`: streaming multipart upload via `kotlinx.io.Source` (`uploadFileFromPath(path: String, folderId: String? = null)` via `SystemFileSystem`, non-replayable `uploadFile(source: Source, fileName: String, folderId: String? = null)`, replayable `uploadFile(fileName: String, folderId: String? = null, sourceFactory: () -> Source)`).
  - Redirects disabled (`followRedirects = false`) on non-replayable POST uploads (and API calls so `3xx` is treated as non-2xx).

- [ ] **Step 1: Scaffold Gradle 9.8.1 KMP project (`libs.versions.toml`, `build.gradle.kts`, wrapper, `.gitignore`) and write failing `commonTest` suites**
  Cover all 21 operations, all 33 canonical fixtures, envelope/status/shape strictness, non-JSON `401`/`403`/`404`/`502`, HTTP `429` + body `500`, non-2xx + body `429` retry, `premim_expire: ""` fallback, streaming non-replayable vs replayable `429` upload retry, 13-read / 7-mutating retry matrix, `Retry-After` NaN/Inf/non-ASCII/overflow + `maxRetryAfter` cap, `RateLimiter` inside `RetryingHttpTransport`, redaction (`toString()`, JSON, bare `?{key}`, `?page=1` intact, redact-before-truncate, no raw Ktor/IO cause), `\`-before-`"` filename & `Content-Type` CR/LF escaping, `created` strict calendar validation, and `ExtrasService`.
- [ ] **Step 2: Run `./gradlew jvmTest testAndroidHostTest` to verify RED**
  Expected: FAIL (missing main classes).
- [ ] **Step 3: Implement `commonMain`, `androidMain`, `jvmMain`, `appleMain`, and `sdks/kotlin/README.md`**
- [ ] **Step 4: Run `./gradlew jvmTest testAndroidHostTest` to verify GREEN**
  Expected: PASS (0 failures, 0 errors).
- [ ] **Step 5: Commit**
  ```bash
  git add sdks/kotlin/
  git commit -m "feat(kotlin): add Full KMP SDK for Android, JVM, and Apple Darwin"
  ```

---

### Task 2: Swift 6.4 SDK (`sdks/swift/`, `DoodStreamSDK`)

**Files:**
- Create: `sdks/swift/Package.swift`, `sdks/swift/.gitignore`, `sdks/swift/README.md`
- Create: `sdks/swift/Sources/DoodStreamSDK/Domain/*.swift` (`DoodStreamConfig`, `RetryPolicy`, `DoodStreamError`, `Sendable` immutable structs, `HttpTransport`, `RateLimiter`, `Sleeper`)
- Create: `sdks/swift/Sources/DoodStreamSDK/Infrastructure/*.swift` (`ApiKeyRedactor`, `DoodStreamJSON`, `URLSessionTransport`, `RetryingHttpTransport`, `MultipartFileBuilder`)
- Create: `sdks/swift/Sources/DoodStreamSDK/Application/*.swift` (`AccountService`, `UploadService`, `RemoteUploadService`, `FolderService`, `FileService`, `ExtrasService`, `Validation`)
- Create: `sdks/swift/Sources/DoodStreamSDK/DoodStreamClient.swift`
- Test: `sdks/swift/Tests/DoodStreamSDKTests/{TestFixtures,ContractTests,RetryAndRedactionTests,UploadStreamingTests,ExtrasAndValidationTests}.swift`

**Interfaces:**
- Consumes: Canonical 33 fixtures from `../../spec/fixtures/` loaded relative to `#filePath`.
- Produces (`DoodStreamSDK` v`1.0.0`, `// swift-tools-version: 6.0`, zero external dependencies, platforms `.iOS(.v15)`, `.macOS(.v12)`, `.tvOS(.v15)`, `.watchOS(.v9)`, `.visionOS(.v1)`, Linux compatible via `#if canImport(FoundationNetworking)`):
  - Full Swift 6 strict concurrency (`Sendable` on config, client, services, models, errors, transport protocol, rate limiter).
  - `DoodStreamClient` (`public final class DoodStreamClient: Sendable` or `struct`) exposing `account`, `upload`, `remoteUpload`, `folders`, `files`, `extras`.
  - Streaming multipart uploads via temp-file assembly + `URLSession.upload(for:fromFile:)` (with `defer` temp-file removal and chunked `FileHandle` / `InputStream` reading — zero full-file RAM buffering): `uploadFile(at fileURL: URL, folderId: String? = nil, fileName: String? = nil)`, non-replayable stream upload (`uploadFile(stream: InputStream, fileName: String, contentType: String = ..., folderId: String? = nil)`), replayable factory upload (`uploadFile(fileName: String, contentType: String = ..., folderId: String? = nil, streamFactory: @escaping @Sendable () throws -> InputStream)`).
  - Custom redacted `CustomStringConvertible` & `CustomDebugStringConvertible` on config, client, services, and transports. Never attach raw `URLError` / `NSError` as `underlyingError`.
  - Disable redirect-following on non-replayable uploads via `URLSessionTaskDelegate` (`completionHandler(nil)`).
  - Tests use **Swift Testing** (`import Testing`, `@Suite`, `@Test`, `#expect`, `#require`).
  - *Toolchain note:* Swift is NOT installed in this VM (Spec §8.3). Perform thorough static syntax/concurrency/Linux-portability/fixture/API audit locally; live `swift test` runs on BOTH `ubuntu-latest` and `macos-latest` in Task 5.

- [ ] **Step 1: Scaffold `Package.swift`, `.gitignore`, and write comprehensive Swift Testing suites under `Tests/DoodStreamSDKTests/`**
  Cover all 21 operations, all 33 canonical fixtures, and every parity rule in Global Constraints.
- [ ] **Step 2: Implement `Domain/`, `Infrastructure/`, `Application/`, `DoodStreamClient.swift`, and `sdks/swift/README.md`**
- [ ] **Step 3: Perform thorough Python static verification audit**
  Verify balanced delimiters (`()`, `[]`, `{}`), valid Swift imports/`#if canImport(FoundationNetworking)`, zero external package deps, `Sendable` annotations, all 33 fixtures in `spec/fixtures/manifest.json` referenced and existing, zero hardcoded secrets, zero Swift 6 `any`/actor-isolation pitfalls.
- [ ] **Step 4: Commit**
  ```bash
  git add sdks/swift/
  git commit -m "feat(swift): add zero-dependency Swift 6.4 SDK for Apple and Linux"
  ```

---

### Task 3: Dart / Flutter SDK (`sdks/dart/`, `doodstream_sdk`)

**Files:**
- Create: `sdks/dart/pubspec.yaml`, `sdks/dart/analysis_options.yaml`, `sdks/dart/.gitignore`, `sdks/dart/README.md`
- Create: `sdks/dart/lib/doodstream_sdk.dart` (pure Dart, **web-safe** — zero unconditional `dart:io` imports!)
- Create: `sdks/dart/lib/doodstream_sdk_io.dart` (`dart:io` extension/helper for `uploadFileFromPath`)
- Create: `sdks/dart/lib/src/domain/*.dart` (`doodstream_config.dart`, `retry_policy.dart`, `errors.dart`, `models.dart`, `ports.dart`)
- Create: `sdks/dart/lib/src/infrastructure/*.dart` (`api_key_redactor.dart`, `doodstream_json.dart`, `http_transport.dart`, `retrying_http_transport.dart`, `multipart_upload.dart`)
- Create: `sdks/dart/lib/src/application/*.dart` (`account_service.dart`, `upload_service.dart`, `remote_upload_service.dart`, `folder_service.dart`, `file_service.dart`, `extras_service.dart`, `validation.dart`)
- Create: `sdks/dart/lib/src/doodstream_client.dart`
- Test: `sdks/dart/test/{contract_test,retry_redaction_test,upload_streaming_test,extras_validation_test}.dart`

**Interfaces:**
- Consumes: Canonical 33 fixtures from `../../spec/fixtures/`.
- Produces (`doodstream_sdk` v`1.0.0`, `environment: sdk: ^3.8.0`, zero `flutter:` dependency, runtime `http: ^1.7.0`, dev `test`, `lints`):
  - `DoodStreamClient` exposing `account`, `upload`, `remoteUpload`, `folders`, `files`, `extras`, and `close()`.
  - Streaming multipart uploads without RAM buffering via `http.StreamedRequest` / `http.MultipartRequest`:
    - `lib/doodstream_sdk.dart`: `uploadFile(Stream<List<int>> stream, {required String fileName, ...})` (non-replayable), `uploadFileReplayable(Stream<List<int>> Function() streamFactory, {required String fileName, ...})` (replayable on `429` reusing `uploadServerUrl`).
    - `lib/doodstream_sdk_io.dart`: `uploadFileFromPath(DoodStreamClient client, String filePath, {String? folderId, ...})` (or top-level helper + extension method using `File(filePath).openRead()` and `File(filePath).length()` so Flutter Web never imports `dart:io`).
  - Injectable `http.Client` and `Sleeper` / `RateLimiter`.
  - Redacted `toString()` on config, client, services, transports, and exceptions (never chaining raw `ClientException` / `SocketException` containing `?key=`).

- [ ] **Step 1: Scaffold `pubspec.yaml`, `analysis_options.yaml`, `.gitignore`, run `/opt/flutter/bin/dart pub get`, and write failing `test/` suites**
  Cover all 21 operations, all 33 canonical fixtures, and every parity rule in Global Constraints.
- [ ] **Step 2: Run `/opt/flutter/bin/dart test` to verify RED**
  Expected: FAIL (missing library files).
- [ ] **Step 3: Implement `lib/src/{domain,infrastructure,application}/`, `lib/doodstream_sdk.dart`, `lib/doodstream_sdk_io.dart`, and `sdks/dart/README.md`**
- [ ] **Step 4: Run `/opt/flutter/bin/dart analyze --fatal-infos && /opt/flutter/bin/dart test` to verify GREEN**
  Expected: PASS (`No issues found!`, 0 failures).
- [ ] **Step 5: Commit**
  ```bash
  git add sdks/dart/
  git commit -m "feat(dart): add pure Dart/Flutter SDK with web-safe core and streaming uploads"
  ```

---

### Task 4: Native Mobile Scalar Snippets (`spec/snippets/{kotlin,swift,dart}/`, 63 files) & Final OpenAPI 3.1 Wiring

**Files:**
- Create: `spec/snippets/kotlin/<operationId>.kt` (21 files)
- Create: `spec/snippets/swift/<operationId>.swift` (21 files)
- Create: `spec/snippets/dart/<operationId>.dart` (21 files)
- Modify: `spec/openapi.yaml` (append `kotlin`, `swift`, `dart` `x-codeSamples` `$ref`s to all 21 operations → **273 total external `$ref`s**)
- Modify: `spec/snippets/README.md`
- Modify: `spec/tests/test_openapi.py`
- Modify: `spec/tests/test_scalar_docs.py`

**Interfaces:**
- Consumes: Exact public APIs implemented in Tasks 1–3.
- Produces: 63 real idiomatic snippet files reading `DOODSTREAM_API_KEY` from env var with zero hardcoded secrets, wired into `spec/openapi.yaml` with `lang` keys matching `info.x-scalar-sdk-installation` verbatim (`kotlin`, `swift`, `dart`; 13 languages × 21 ops = 273 total `$ref`s).

- [ ] **Step 1: Extend `spec/tests/test_openapi.py` and `spec/tests/test_scalar_docs.py` to require all 13 languages (`shell` + all 12 first-class SDKs) = 273 `$ref` snippets**
- [ ] **Step 2: Run `python3 -m unittest spec/tests/test_openapi.py spec/tests/test_scalar_docs.py -v` to verify RED**
- [ ] **Step 3: Author all 63 snippet files matching exact Tasks 1–3 APIs, wire `$ref`s into `spec/openapi.yaml`, and update `spec/snippets/README.md`**
- [ ] **Step 4: Syntax-check snippets locally (Dart analysis/syntax check, Ruby Psych duplicate-key check on `spec/openapi.yaml`, balanced delimiters + env-var/secret scan on Kotlin & Swift) and run `python3 -m unittest spec/tests/test_openapi.py spec/tests/test_scalar_docs.py -v` to verify GREEN**
- [ ] **Step 5: Commit**
  ```bash
  git add spec/snippets/ spec/openapi.yaml spec/tests/test_openapi.py spec/tests/test_scalar_docs.py
  git commit -m "feat(spec): add 63 native mobile SDK snippets and wire final OpenAPI 3.1 refs"
  ```

---

### Task 5: Mobile CI Matrix (`ubuntu-latest` + `macos-latest`) & Final Root Hub README

**Files:**
- Modify: `.github/workflows/ci-sdks.yml` (keep `"on":` quoted for Ruby Psych YAML 1.1; preserve all 9 backend jobs; add 5 native mobile jobs covering Kotlin JVM/Android, Kotlin Apple Darwin on `macos-latest`, Swift Linux on `ubuntu-latest`, Swift Apple on `macos-latest`, and Dart on `ubuntu-latest`)
- Modify: `spec/tests/test_workflows.py` (assert all 12 SDKs + `macos-latest` runners)
- Modify: `README.md` (mark Milestone 4 **Complete** — all 12 first-class SDKs + React Native/Expo complete, live relative links to `sdks/{kotlin,swift,dart}/`, update snippet count to `252 SDK snippets / 273 total with cURL`, preserve single trailing LF)

- [ ] **Step 1: Extend `spec/tests/test_workflows.py` with failing assertions for Kotlin, Swift, and Dart CI jobs (including `macos-latest` runners)**
- [ ] **Step 2: Run `python3 -m unittest spec/tests/test_workflows.py -v` to verify RED**
- [ ] **Step 3: Update `.github/workflows/ci-sdks.yml` and root `README.md`**
- [ ] **Step 4: Run `python3 -m unittest discover -s spec/tests -v` and Ruby Psych duplicate-key check on `.github/workflows/ci-sdks.yml` to verify GREEN**
- [ ] **Step 5: Commit**
  ```bash
  git add .github/workflows/ci-sdks.yml spec/tests/test_workflows.py README.md
  git commit -m "ci(sdks): add native mobile matrix and finalize hub README"
  ```

---

## Self-Review Summary

- **Spec coverage:** Implements the final 3 Milestone 4 SDKs (Spec §6.2 & §8.2 — Kotlin Full KMP, Swift 6.4, Dart/Flutter), wires the final 63 Scalar snippets (273 total `$ref`s across `shell` + 12 SDKs), extends `.github/workflows/ci-sdks.yml` with `ubuntu-latest` + `macos-latest` coverage for all 12 SDKs, and marks the roadmap complete in root `README.md`.
- **Cross-SDK parity:** Carries forward every hardening learned across Milestones 2 and 3 (strict `status == 200`, non-2xx override allowlist `{401, 403, 404, 429}`, non-2xx body `429` retry, `3xx` non-2xx, 3 canonical auth phrases on 2xx missing/null status only, non-JSON `401`/`403`/`404` typed errors, `RateLimiter` in `RetryTransport`, non-replayable redirect protection, `\`-before-`"` filename & `Content-Type`/form CR/LF sanitization, `Retry-After` finiteness/non-ASCII/overflow guards + `maxRetryAfter` cap, pre-URI-parse whitespace & query/fragment rejection in `ExtrasService`).
- **Proportion:** Concise task contracts, interfaces, exact commands, and local-vs-CI matrix — zero pasted implementation transcripts.
