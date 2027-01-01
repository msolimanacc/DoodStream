# DoodStream Multi-Language SDK Design Specification

**Date:** 2027-01-01  
**Status:** Ready for User Approval  
**Repository:** `msolimanacc/DoodStream`  
**Upstream API Reference:** https://doodstream.com/api-docs

---

## 1. Intent & Why

Convert `msolimanacc/DoodStream` from a legacy .NET 6 C#-only library (`DoodStream.Core` v1.0.1) into a unified, multi-language DoodStream SDK monorepo paired with a canonical OpenAPI 3.1.0 specification and a static Scalar interactive API reference.

The primary audience is **backend developers** and **native mobile / cross-platform developers** who need production-grade, clean-architecture, idiomatic SDKs targeting verified **January 2027 LTS / latest stable** runtimes and libraries to manage DoodStream accounts, folders, files, local/remote video uploads, and embed extras.

---

## 2. Goals, Non-Goals, and Anti-Goals

### Goals
- Provide complete coverage of all **21 DoodStream HTTP operations** (Account, Upload, Remote Upload, Folders, Files) plus **3 zero-network Embed Extras URL builders** (and one composable embed URL helper).
- Maintain a single canonical **OpenAPI 3.1.0 specification** (`spec/openapi.yaml`), shared JSON contract test fixtures (`spec/fixtures/`), and a static **Scalar UI** (`@scalar/api-reference@1.89.0`) hosted at `docs/api/index.html` with `info.x-scalar-sdk-installation` and `$ref`-backed `x-codeSamples` for all first-class SDKs.
- Ship **12 hand-crafted, clean-architecture, idiomatic first-class SDKs**:
  - **Backend (9):** C# (.NET 10 LTS), TypeScript / Node.js 26 LTS (also covering React Native 0.89 / Expo SDK 58 and Web), Python (3.14 / 3.15), Go (1.27), Java (25 LTS), PHP (8.5 / 8.6), Rust (2024 edition), Ruby (4.0 / 4.1), Elixir (1.20 / OTP 29).
  - **Native Mobile & Cross-Platform (3):** Kotlin (2.5 full KMP: Android / JVM / Apple Darwin), Swift (6.4 Apple & Linux), Dart / Flutter (3.14 / 3.50).
- Provide ready-to-run **OpenAPI Generator and Kiota configurations** (`spec/codegen/`) so developers in any remaining long-tail language (C++, Scala, OCaml, Perl, etc.) can generate a client from the same spec.
- Target verified **January 2027 LTS / latest stable** runtimes and dependencies (explicitly avoiding EOL releases such as .NET 8, PHP 8.2, Python 3.10, and Go 1.25).
- Fix every bug and drift identified in the legacy C# v1.0.1 library:
  - Update default API base URL from `https://doodapi.com/api/` to configurable `https://doodapi.co/api`.
  - Update default embed base URL from hardcoded `//dood.re` to configurable `https://dood.so`.
  - Add missing endpoints (`GET /folder/list`, `GET /file/move`) and missing `created` filter on `GET /file/list`.
  - Fix wrong route in `ManageFileAPI`: `file/status` → `file/check`.
  - Fix wrong date format in `AccountAPI`: `"YYYY-MM-DD"` (literal tokens in .NET) → `"yyyy-MM-dd"`.
  - Fix `NullReferenceException` when `GetAPI` passes a `null` query dictionary (e.g., `urlupload/list`, `urlupload/slots`).
  - Fix missing JSON mapping for reserved keyword field `"public"` (`_Public` in v1 `ListDlDto`).
  - Remove non-thread-safe shared mutable `Dictionary<string, string> data` on `BaseConfigure`.
  - Remove blocking `.Result` calls (`ManageExtraAPI` constructor and `UploadAPI.UploadFile(string, ...)`).
  - Replace full-file in-memory buffering (`File.ReadAllBytes` / `IFormFileEx.ConvertToByte`) with streaming multipart uploads.
  - Strictly URL-encode all query parameter keys and values.
  - Replace silent `default(T)` returns on HTTP errors with typed exceptions.
  - Handle DoodStream's 10 req/s HTTP `429` rate limit with configurable exponential backoff + jitter.
  - Reuse HTTP client connections instead of instantiating `new HttpClient()` per call.

### Non-Goals
- Building a backend proxy server or hosted SaaS wrapper for DoodStream.
- Automatically publishing packages to external registries (NuGet, npm, PyPI, Maven Central, Packagist, crates.io, RubyGems, Hex.pm, pub.dev, CocoaPods) during initial implementation. Packages must be publication-ready in metadata and layout; credentialed publishing is left to repository maintainers via release workflows.
- Preserving backward API compatibility with the buggy v1.0.1 C# classes (`AccountAPI`, `ManageFileAPI`, `ManageFolderAPI`, `ManageExtraAPI`, `UploadAPI`, `RemoteUploadAPI`, `BaseConfigure`). Version 2 is a clean break; v1 remains preserved in git history/tags.
- Building a separate React Native native module. The TypeScript SDK's zero-`node:*` WinterCG core supports React Native 0.89 and Expo SDK 58 out of the box.

### Anti-Goals
- Dumping auto-generated boilerplate into `sdks/` and presenting it as clean architecture.
- Buffering entire video files into RAM prior to multipart upload.
- Leaking raw API keys (`key=...` or `api_key=...`) in exception messages, logs, or `toString()` / `Debug` output.
- Hardcoding `doodapi.com` or `dood.re` without configurability when DoodStream rotates domains.
- Silently routing developer API keys through a third-party Try-It proxy in the public static Scalar documentation.

---

## 3. Approaches Considered & Decision

| Approach | Summary | Trade-offs | Decision |
|---|---|---|---|
| **1. Hybrid: OpenAPI 3.1 + Scalar UI + Hand-Crafted Clean-Architecture SDKs + Long-Tail Codegen** | Author `spec/openapi.yaml` and shared `spec/fixtures/` as the canonical contract, serve static Scalar UI docs, hand-craft 12 idiomatic clean-architecture SDKs under `sdks/<lang>/`, and include `spec/codegen/` configs for long-tail languages. | Highest backend and mobile adoption, clean handling of DoodStream's quirky HTTP API, universal language coverage. More code to maintain across 12 SDKs, mitigated by shared fixtures and contract tests. | **Chosen** |
| **2. Pure Spec-First Code Generation** | Author `spec/openapi.yaml` plus generator templates to auto-generate 10+ SDKs into `sdks/`. | Lowest maintenance cost, widest instant language count. **Fails adoption bar:** generated clients feel unidiomatic and handle two-step dynamic-CDN streaming uploads, inconsistent JSON shapes (`{}` vs `[]`, string booleans, string-or-int `status`), and client-side Extras builders poorly. | Rejected |
| **3. Pure Hand-Crafted Monorepo (No OpenAPI / Codegen)** | Build only hand-crafted SDKs with shared tests and omit OpenAPI and Scalar. | Simplest repo layout. Leaves developers in unlisted languages with no spec, no codegen path, and no interactive API reference. | Rejected |
| **4. Shared Rust Core + FFI / UniFFI Bindings** | Implement HTTP and models once in Rust and expose bindings to every other language. | Single core implementation. Native binary distribution per OS/architecture and non-idiomatic async/FFI overhead hurt adoption in Go, PHP, serverless Node, and React Native. | Ruled Out |

---

## 4. Complete DoodStream API Specification & Real-World Quirks

- **Default API Base URL:** `https://doodapi.co/api` (configurable, trailing slash normalized away).
- **Default Embed Base URL:** `https://dood.so` (configurable, trailing slash normalized away).
- **Authentication:** Query parameter `key={api_key}` on all API GET requests; both query string `?{api_key}` and multipart field `api_key` on the dynamic upload server POST.
- **Rate Limit:** 10 requests/second (`{"msg":"Too Many Requests","status":"429"}`).

### 4.1 Complete Endpoint Inventory (21 HTTP Operations)

#### Account (3)
| # | Method & Path | Query Parameters | Normalized Result Model (Unwrapped `T`) |
|---|---|---|---|
| 1 | `GET /account/info` | *(auth only)* | `AccountInfo` (`email: string`, `balance: string`, `storageUsed: int64`, `storageLeft: int64?`, `isStorageUnlimited: bool`, `premiumExpire: string?` mapped from `premim_expire` with fallback to `premium_expire`) |
| 2 | `GET /account/stats` | `last?` (int), `from_date?` (`YYYY-MM-DD`), `to_date?` (`YYYY-MM-DD`) | `AccountStat[]` (`profitViews: string`, `downloads: int64`, `views: int64`, `day: string`, `profitTotal: string`) |
| 3 | `GET /dmca/list` | `per_page?` (int, default 500), `page?` (int) | `DmcaItem[]` (`reportedOn: string`, `protectedDownload: string`, `protectedEmbed: string`, `fileCode: string` ← `file_code`, `folderId: string` ← `fld_id`, `disabledOn: string`) |

#### Upload (3)
| # | Method & Path | Request / Parameters | Normalized Result Model (Unwrapped `T`) |
|---|---|---|---|
| 4 | `GET /upload/server` | *(auth only)* | `UploadServer` (`url: string` from `result`, e.g. `https://xxx.cloudatacdn.com/upload/01`) |
| 5 | `POST {uploadServerUrl}?{api_key}` | `multipart/form-data`: `api_key`, `file` (streaming part), `fld_id?` | `UploadedFile[]` (`downloadUrl`, `singleImg`, `status: int`, `fileCode` ← `filecode`, `splashImg`, `canPlay: bool`, `size: int64`, `length: int64`, `uploaded: string`, `protectedEmbed`, `protectedDownload` ← `protected_dl`, `title`) |
| 6 | `GET /file/clone` | `file_code` (required), `fld_id?` | `ClonedFile` (`embedUrl`, `downloadUrl`, `protectedDownload` ← `protected_download`, `protectedEmbed`, `fileCode` ← `filecode`) |

*Service contract:* `UploadService` exposes high-level streaming `uploadFile(...)` (chaining operations 4 + 5) as well as low-level `getUploadServer()` and `uploadToServer(...)`.

#### Remote Upload (5)
| # | Method & Path | Query Parameters | Normalized Result Model (Unwrapped `T`) |
|---|---|---|---|
| 7 | `GET /upload/url` | `url` (required), `fld_id?`, `new_title?` | `RemoteUploadAdded` (`fileCode` ← `result.filecode`, `newTitle: string` ← top-level `new_title`, `totalSlots: int64` ← top-level `total_slots`, `usedSlots: int64` ← top-level `used_slots`) |
| 8 | `GET /urlupload/list` | *(auth only)* | `RemoteUploadItem[]` (`bytesTotal: int64`, `created: string`, `remoteUrl: string`, `status: string`, `fileCode` ← `file_code`, `bytesDownloaded: int64`, `folderId` ← `folder_id`) |
| 9 | `GET /urlupload/status` | `file_code` (required) | `RemoteUploadItem[]` (same shape as #8) |
| 10 | `GET /urlupload/slots` | *(auth only)* | `RemoteUploadSlots` (`totalSlots: int64` ← top-level `total_slots`, `usedSlots: int64` ← top-level `used_slots`) |
| 11 | `GET /urlupload/actions` | `restart_errors?` (`0\|1`), `clear_errors?` (`0\|1`), `clear_all?` (`0\|1`), `delete_code?` (file code) | `RemoteUploadActionResult` (`msg: string`, `status: int`, `serverTime: string`) |

*Service contract:* `RemoteUploadService` exposes typed convenience methods `restartErrors()`, `clearErrors()`, `clearAll()`, `deleteTransfer(fileCode)`, plus generic `performActions(options)`.

#### Folders (3)
| # | Method & Path | Query Parameters | Normalized Result Model (Unwrapped `T`) |
|---|---|---|---|
| 12 | `GET /folder/create` | `name` (required), `parent_id?` | `CreatedFolder` (`folderId: string` from `result.fld_id`) |
| 13 | `GET /folder/rename` | `fld_id` (required), `name` (required) | `bool` (coerced from `"true"` / `true`) |
| 14 | `GET /folder/list` | `fld_id` (default `"0"` for root), `only_folders?` (bool → `0\|1`) | `FolderContents` (`folders`: `FolderItem[]` `{name: string, code: string, folderId: string ← fld_id}`, `files`: `FileListItem[]`) |

#### Files (7)
| # | Method & Path | Query Parameters | Normalized Result Model (Unwrapped `T`) |
|---|---|---|---|
| 15 | `GET /file/list` | `page?` (int), `per_page?` (int `1..200`), `fld_id?`, `created?` (timestamp `"YYYY-MM-DD HH:MM:SS"` or non-negative int minutes ago) | `FileListPage` (`totalPages: int`, `resultsTotal: int64`, `results: int`, `files`: `FileListItem[]`) |
| 16 | `GET /file/check` | `file_code` (required; single string or list joined with `,`) | `FileStatusItem[]` (`status: string`, `fileCode` ← `filecode`) |
| 17 | `GET /file/info` | `file_code` (required; single string or list joined with `,`) | `FileInfoItem[]` (`singleImg`, `status: int`, `fileCode` ← `filecode`, `splashImg`, `canPlay: bool`, `size: int64`, `views: int64`, `length: int64`, `uploaded: string`, `lastView: string?`, `protectedEmbed`, `protectedDownload` ← `protected_dl`, `title`) |
| 18 | `GET /file/image` | `file_code` (required; single string or list joined with `,`) | `FileImageItem[]` (`status: int`, `fileCode` ← `filecode`, `title`, `singleImg`, `thumbImg`, `splashImg`) |
| 19 | `GET /file/rename` | `file_code` (required), `title` (required) | `bool` (coerced from `"true"` / `true`) |
| 20 | `GET /file/move` | `file_code` (required), `fld_id` (required, `"0"` for root) | `bool` (coerced from `"true"` / `true`) |
| 21 | `GET /search/videos` | `search_term` (required) | `FileListItem[]` (live API returns array of file objects; gracefully handles doc quirk `"true"` / `{}` / `""` as empty list) |

#### Shared `FileListItem` Wire Schema (from `doodstream.com/api-docs` `folder/list` & `file/list`)
| Wire JSON Key | Normalized Field | Type | Normalization Note |
|---|---|---|---|
| `download_url` | `downloadUrl` | `string` | Direct download URL |
| `single_img` | `singleImg` | `string` | Snapshot image URL |
| `file_code` *(alt: `filecode`)* | `fileCode` | `string` | Opaque ID; accept both wire spellings |
| `canplay` | `canPlay` | `bool` | Accepts `1`/`0`, `"1"`/`"0"`, or boolean |
| `length` | `length` | `int64` | Duration in seconds; accepts int or numeric string |
| `views` | `views` | `int64` | View count; accepts int or numeric string |
| `uploaded` | `uploaded` | `string` | Raw server timestamp (no guaranteed timezone offset) |
| `public` | `isPublic` | `bool` | Reserved keyword mapped cleanly; accepts `"1"`/`"0"`, `1`/`0`, or boolean |
| `fld_id` *(alt: `folder_id`)* | `folderId` | `string` | Opaque folder ID; accept both wire spellings |
| `title` | `title` | `string` | Video title |

#### Normalized Scalar Type Rules (Cross-Language Standard)
- **Return shape:** Every service method returns the **unwrapped normalized model `T`** directly (e.g., `AccountInfo`, `FileListPage`, `bool` for rename/move) rather than wrapping in `ApiResponse<T>`. Envelope metadata (`msg`, `status`, `server_time`) is checked on every response and surfaced on errors (`ApiError`) and on `RemoteUploadActionResult` (`#11`, which has no `result` payload).
- **IDs & file codes:** Always `string` (never integers), mapping inconsistent wire names (`file_code` vs `filecode`, `fld_id` vs `folder_id`, `protected_dl` vs `protected_download`).
- **Counts, sizes, durations, slots:** `int64` (or JS safe `number` / Dart `int`), parsed defensively from either JSON numbers or numeric strings.
- **Flags (`canplay`, `public`):** Native `bool`, parsed from `1`/`0`, `"1"`/`"0"`, or JSON booleans.
- **Monetary amounts (`balance`, `profit_views`, `profit_total`):** Preserved as exact decimal `string` (e.g., `"0.00000"`) across the contract to prevent floating-point rounding drift in languages without native decimals.
- **`storage_left`:** `storageLeft: int64?` (nullable bytes) paired with `isStorageUnlimited: bool` (`true` when upstream returns `"unlimited"`). `storage_used` is `int64` bytes.
- **Timestamps (`uploaded`, `last_view`, `created`, `reported_on`, `disabled_on`, `premim_expire`, `server_time`):** Raw `string` (nullable when empty, e.g., `last_view: ""` → `null`/`None`/`nil`) because DoodStream does not document timezone offsets (`"2017-08-11 04:30:07"`). Calendar day `day` is `"YYYY-MM-DD"` string.
- **`GET /file/list` `created` filter:** Accepts either a raw timestamp string (`"YYYY-MM-DD HH:MM:SS"`) or a non-negative integer (minutes ago); reject empty strings or negative integers with `ValidationError`.
- **`folder/list` `only_folders=1`:** Missing or `null` `files` (or `folders`) normalize to empty list `[]`.
- **Non-JSON / HTML upload CDN responses:** If `POST {uploadServerUrl}` returns non-JSON or HTML error output, raise `ApiError` carrying the HTTP status and a truncated, key-redacted body snippet.

### 4.2 Extras URL Builders (Zero Network Calls)
All builders accept a bare file code (`"xxx"`), a protected/relative embed path (`"/e/xxx"`), or a full embed URL (`"https://dood.so/e/xxx"` or any mirror host like `"https://dood.re/e/xxx"`), **extract the file code, and rewrite the origin to the configured `embedBaseUrl`** without making any HTTP request:
1. `buildRemoteSplashUrl(fileCodeOrEmbedPath, posterUrl)` → `{embedBaseUrl}/e/{code}?c_poster={encoded}`
2. `buildRemoteSubtitlesUrl(fileCodeOrEmbedPath, subtitles)` → `{embedBaseUrl}/e/{code}?c1_file={encoded}&c1_label={encoded}&c2_file=...`
3. `buildRemoteSubtitleJsonUrl(fileCodeOrEmbedPath, subtitleJsonUrl)` → `{embedBaseUrl}/e/{code}?subtitle_json={encoded}`
4. `buildEmbedUrl(fileCodeOrEmbedPath, options)` → composable helper combining optional `posterUrl` with either `subtitles` OR `subtitleJsonUrl`; throws `ValidationError` if both `subtitles` and `subtitleJsonUrl` are supplied simultaneously.

### 4.3 Mandatory Upstream Quirk Normalizations & Resilience Rules
Verified against shared synthetic fixtures derived from `https://doodstream.com/api-docs` in `spec/fixtures/` in every SDK:
1. **String-or-int envelope `status`:** Parse both integer (`200`) and string (`"429"`) seamlessly.
2. **API-level error statuses inside HTTP 200:** When the response JSON carries a non-200 `status`, throw/return the typed error: `403` (or invalid-key message) → `AuthenticationError`, `429` → `RateLimitError`, `404` → `NotFoundError`, all others → `ApiError`.
3. **Empty stats object quirk:** `account/stats` returning `"Not enough reports data"` with `"result": {}` normalizes to an empty list `[]`.
4. **Account field quirks:** Map upstream typo `premim_expire` to `premiumExpire` (falling back to `premium_expire` if DoodStream fixes the typo); parse `storage_left` into `storageLeft: int64?` + `isStorageUnlimited: bool`.
5. **String booleans:** Normalize `"true"` / `"false"` (case-insensitive) and JSON booleans `true` / `false` on `folder/rename`, `file/rename`, and `file/move` to native booleans.
6. **Reserved keyword field `"public"`:** Map JSON `"public"` (`"0"` / `"1"` or `0` / `1`) cleanly to `isPublic` (or idiomatic equivalent like `is_public` / `IsPublic`) without colliding with language keywords.
7. **`search/videos` polymorphic response:** Accept an array of `FileListItem` objects from live responses; gracefully treat `"true"`, `{}`, `""`, or `null` (documented quirk) as an empty list `[]`.
8. **Idempotency-safe rate-limit retry & backoff:** Respect DoodStream's 10 req/s limit with configurable exponential backoff + jitter (`maxRetries = 3`, `baseDelay = 500ms` by default), honoring `Retry-After` headers when present:
   - **HTTP `429` and API-level `429`:** Automatically retried on **all** endpoints (a `429` rejection guarantees the request was not executed).
   - **Transient `5xx`:** Automatically retried **only on idempotent read endpoints** (`account/info`, `account/stats`, `dmca/list`, `upload/server`, `urlupload/list`, `urlupload/status`, `urlupload/slots`, `folder/list`, `file/list`, `file/check`, `file/info`, `file/image`, `search/videos`). **Never** auto-retried on mutating endpoints (`folder/create`, `folder/rename`, `file/rename`, `file/move`, `file/clone`, `upload/url`, `urlupload/actions`) or `POST {uploadServerUrl}`.
   - **Non-seekable streaming uploads:** Never buffer streams into RAM to enable retries. Retry `POST {uploadServerUrl}` on `429` **only** when the caller provides a replayable source (file path or stream-factory callback); reuse the same `uploadServerUrl` on `429` (only re-fetch `GET /upload/server` if step 4 itself failed).
   - Provide an optional client-side rate-limiter hook (disabled by default to avoid global state in short-lived serverless environments).
9. **API key redaction:** Mask/strip `key=` query values and `api_key` form fields in every exception message, debug formatter, log hook, and string representation.

---

## 5. Shared Clean Architecture Blueprint

Every one of the 12 SDKs implements the exact same layered dependency rule:

```
Application (Services)  ──▶  Domain  ◀──  Infrastructure (Transport)
          ▲                                         ▲
          └────────── DoodStreamClient ─────────────┘
                    (Composition Root)
```

### Layer Responsibilities
- **Domain (`domain/`)** — Zero HTTP or framework imports:
  - `DoodStreamConfig`: `apiKey`, `baseUrl` (`"https://doodapi.co/api"`), `embedBaseUrl` (`"https://dood.so"`), `timeout` (`30s`), `uploadTimeout` (`10m`), `retryPolicy` (`maxRetries = 3`, `baseDelay = 500ms`, `maxDelay`, jitter), optional `userAgent`.
  - Immutable typed models for every endpoint (returned unwrapped directly from services) and internal envelope parsing metadata (`ResponseMetadata { status, msg, serverTime }`).
  - Typed error hierarchy:
    - `DoodStreamError` (base)
      - `ValidationError` (invalid inputs caught before network call)
      - `AuthenticationError` (missing/invalid API key, HTTP/API `401`/`403`)
      - `RateLimitError` (HTTP/API `429`, exposes optional `retryAfter`)
      - `NotFoundError` (HTTP/API `404`)
      - `ApiError` (non-200 HTTP or envelope `status`; exposes `status`, `apiMessage`, `serverTime`)
      - `NetworkError` (timeouts, DNS/TLS/transport failures)
  - Port interfaces:
    - `HttpTransport` exposing `get(path, query, isIdempotent)` and `postMultipart(absoluteUrl, fields, filePart)` (with replayability flag / stream factory so retry skips non-seekable streams).
    - Optional clock/sleeper port for instant, deterministic retry tests.
- **Infrastructure (`infrastructure/`)**:
  - Idiomatic LTS HTTP adapter wrapping an injectable native client/handler/engine.
  - Strict query URL encoding and trailing-slash normalization.
  - Streaming multipart upload supporting file paths, streams/readers, stream factories (for retryable uploads), and byte buffers/Blobs without loading entire files into RAM.
  - JSON parser implementing all 7 upstream quirk normalizers from Section 4.3.
  - Retry/backoff decorator implementing idempotency-safe exponential backoff + jitter and `Retry-After` parsing.
  - API-key redaction utility applied to URLs and error payloads.
- **Application / Services (`application/` or `services/`)**:
  - `AccountService`, `UploadService`, `RemoteUploadService`, `FolderService`, `FileService`, `ExtrasService`.
  - Performs strict boundary validation (e.g., non-empty `fileCode` / `name` / `url`, `perPage` in `1..200`, valid `YYYY-MM-DD` date formatting, non-empty subtitles list, mutually exclusive `subtitles` vs `subtitleJsonUrl`) throwing `ValidationError` before any network call.
  - Depends **only** on Domain models, errors, and the `HttpTransport` port.
- **Composition Root**:
  - `DoodStreamClient` instantiating default transport + retry wrapper + all 6 services exposed as `.account`, `.upload`, `.remoteUpload`, `.folders`, `.files`, `.extras`.
  - Idiomatic lifecycle management (`IDisposable`, `Close()`, `close()`, context managers `__enter__`/`__exit__` & `__aenter__`/`__aexit__`, `Drop`).
  - Idiomatic framework DI helpers where standard (e.g., `services.AddDoodStream(...)` via `IHttpClientFactory` in .NET).

---

## 6. Verified January 2027 Runtime, Library & Package Matrix

All versions below were verified directly against upstream release feeds, `endoflife.date`, and package registries on **2027-01-01**.

### 6.1 Backend SDKs (9)

| Language & Path | Package Coordinate | Min Target → Active LTS / Latest (Jan 2027) | Core Libraries & Testing | Platform / Idiom Notes |
|---|---|---|---|---|
| **TypeScript / Node**<br>`sdks/typescript/` | `@msolimanacc/doodstream-sdk` | `Node >=24` → **Node 26 Active LTS (`26.15.1`)**, TypeScript **`7.1.2`** *(compatible w/ TS 6.0.3+; Node 22 EOL Apr 2027)* | Native `fetch` (`undici 8.14.1`), built-in `JSON`, `vitest 5.1.2` | Main export `"."` has **zero `node:*` imports** so **React Native `0.89.1` / Expo SDK `58`** and browsers work natively: accepts `Blob \| File \| Uint8Array \| ReadableStream<Uint8Array>` **or** an optional prebuilt `FormData` passthrough (for bare RN `{ uri, name, type }` descriptors), optional custom `fetch`, and `AbortController` timeout. Node filesystem streaming upload (`uploadFileFromPath`) lives in `"./node"` subpath. |
| **C# / .NET**<br>`sdks/csharp/` | `DoodStream.Sdk` (NuGet) | **`net10.0` LTS** (`10.0.16`, C# 14); tested on **`net11.0` STS** (`11.0.1`, C# 15) *(.NET 8 EOL Nov 2026)* | `Microsoft.Extensions.Http 10.0.16`, in-box `System.Text.Json`, `xunit.v3 4.0.4` | Zero Newtonsoft dependency. `StreamContent` multipart upload, `CancellationToken` on every async method, `AddDoodStream(...)` DI extension. |
| **Python**<br>`sdks/python/` | `doodstream-sdk` (PyPI) | `>=3.12` → **Python 3.14 (`3.14.11`) / 3.15 (`3.15.3`)** *(3.10 EOL Oct 2026)* | `httpx 0.29.0`, `pydantic 2.14.4` (frozen models), `pytest 9.2.0` | Ships both `DoodStreamClient` (sync) and `AsyncDoodStreamClient` (async) with context managers and streaming file uploads. |
| **Go**<br>`sdks/go/` | `github.com/msolimanacc/DoodStream/sdks/go` | **`go 1.26`** → **Go `1.27.5`** *(1.25 EOL Aug 2026; 1.26 EOL ~Feb 2027)* | Stdlib `net/http`, `encoding/json`, `io.Pipe` + `mime/multipart`, `testing` + `net/http/httptest` | Zero external dependencies. Starts at **`v1.0.0`** (no `/v2` module suffix). `context.Context` first arg, functional options `WithBaseURL(...)`, streaming multipart via `io.Pipe`. |
| **Java**<br>`sdks/java/` | `io.github.msolimanacc:doodstream-sdk` | **Java 21 LTS** (`21.0.13.1`) → **Java 25 LTS** (`25.0.5.1`) | Stdlib `java.net.http.HttpClient`, **Jackson 3 LTS** (`tools.jackson.core:jackson-databind:3.1.10`), **JUnit 6** (`6.1.3`) | Immutable Java `record` DTOs, sync + `CompletableFuture` async variants or clean async builders, streaming `BodyPublisher`. |
| **PHP**<br>`sdks/php/` | `msolimanacc/doodstream-sdk` (Packagist) | `>=8.4` → **PHP 8.5 (`8.5.14`) / 8.6 (`8.6.1`)** *(8.2 EOL Dec 31, 2026)* | PSR-18 (`psr/http-client 1.0.3`, `psr/http-factory 1.1.0`, `psr/http-message 2.0`), default `guzzlehttp/guzzle 8.9.1`, `phpunit/phpunit 13.5.7` | `readonly` DTO classes, `ext-json`, strict types, streaming `fopen`/PSR-7 stream uploads. |
| **Rust**<br>`sdks/rust/` | `doodstream-sdk` (crates.io) | MSRV **`1.85.0` (`edition = "2024"`)** → **`1.101.0`** | `reqwest 0.13.6`, `tokio 1.53.5` LTS (`1.55.1` compatible), `serde 1.0.230` + `serde_json 1.0.158`, `wiremock 0.6.5` | Redacted `Debug` impl for `DoodStreamConfig`, streaming `reqwest::Body::wrap_stream`, builder API, `thiserror` error enum. |
| **Ruby**<br>`sdks/ruby/` | `doodstream-sdk` (RubyGems) | `>=3.4` → **Ruby 4.0 (`4.0.10`) / 4.1 (`4.1.0`)** *(3.3 EOL Mar 2027)* | `faraday 2.17.0` + `faraday-multipart`, built-in `json`, `rspec 3.13.2` + `webmock 6.0.0` | Immutable `Data.define` models, streaming `Faraday::Multipart::FilePart`. |
| **Elixir**<br>`sdks/elixir/` | `doodstream_sdk` (Hex) | `~> 1.18` + OTP `27` → **Elixir `1.20.5` + OTP `28 / 29`** *(OTP 27 EOL May 2027)* | `req 0.7.5`, built-in `JSON` module, `ExUnit` + `Req.Test` (`plug 1.21.0`) | Struct-based immutable client & models, `{:ok, result} \| {:error, %DoodStreamSDK.Error{}}` tuples, streaming `File.stream!`. |

### 6.2 Native Mobile & Cross-Platform SDKs (3 + RN/Expo via TypeScript)

| Platform & Path | Package Coordinate | Min Target → Latest Stable (Jan 2027) | Core Libraries & Testing | Platform / Idiom Notes |
|---|---|---|---|---|
| **Kotlin (Full KMP: Android / JVM / Apple Darwin)**<br>`sdks/kotlin/` | `io.github.msolimanacc:doodstream-sdk-kotlin` | **Kotlin `2.5.0`**, Gradle `9.9.4`, AGP `9.5.3`, `minSdk 24`, `compileSdk 37` | Ktor Client **`3.6.3`** (OkHttp engine on Android/JVM, Darwin engine on Apple, `ktor-client-mock`), `kotlinx.serialization 1.13.0`, `kotlinx.coroutines 1.11.0`, `kotlin-test 2.5.0` / JUnit `6.1.3` | **Full KMP** targets: `android` (via **`com.android.kotlin.multiplatform.library`**, NOT deprecated `com.android.library`), `jvm`, `iosArm64`, `iosSimulatorArm64`, and `macosArm64`. Uses `expect`/`actual` (or `kotlinx-io`) streaming multipart upload in `commonMain` with zero `java.io.File` leakage. Injectable `HttpClientEngine` for deterministic `commonTest`. Apple targets tested on `macos-latest` in CI. |
| **Swift (Apple & Linux)**<br>`sdks/swift/` | `DoodStreamSDK` (SwiftPM) | **Swift `6.4.4`** (`swift-tools-version: 6.0` for broad Xcode 26+ reach, strict concurrency `Sendable`) | Zero external deps: `Foundation` (`#if canImport(FoundationNetworking)` for Linux), `URLSession` `async/await`, `Codable`, **Swift Testing** (`@Suite`, `@Test`, `#expect`) | Warning-free SwiftPM 6.4 floor: `.iOS(.v15)`, `.macOS(.v12)`, `.tvOS(.v15)`, `.watchOS(.v9)`, `.visionOS(.v1)`. Streaming multipart via temp-file/stream upload. |
| **Dart / Flutter**<br>`sdks/dart/` | `doodstream_sdk` (pub.dev) | Pure Dart (`sdk: ^3.8.0`), verified against **Dart `3.14.5` / Flutter `3.50.4`** | `http ^1.7.0` (`http.Client` injectable + `http.MultipartRequest` + `MockClient`), `test ^1.34.0`, `lints ^6.1.0` | No `flutter:` dependency so it works identically in Flutter mobile/web/desktop and Dart CLI/server apps. |
| **React Native / Expo** | *(Covered by `@msolimanacc/doodstream-sdk`)* | **RN `0.89.1` / Expo SDK `58` (`58.1.5`)** | WinterCG global `fetch`, `FormData` (`Blob \| File \| Uint8Array \| ReadableStream`, or prebuilt `FormData`), `AbortController` | No separate native package; see TypeScript row above. Never manually set `Content-Type: multipart/form-data` boundary. |

---

## 7. OpenAPI 3.1, Scalar UI & Long-Tail Codegen

### 7.1 `spec/openapi.yaml`
- OpenAPI **`3.1.0`** covering all **21 HTTP operations**, tagged by service group (`Account`, `Upload`, `Remote Upload`, `Folders`, `Files`), with `components.securitySchemes.apiKeyQuery` (`type: apiKey`, `in: query`, `name: key`).
- `info.x-scalar-sdk-installation` entries for all 12 first-class SDKs with real install commands (`dotnet add package`, `npm install`, `pip install` / `uv add`, `go get`, Gradle/Maven, `composer require`, `cargo add`, `gem install`, Mix dep, SwiftPM, `dart pub add`).
- Per-operation `x-codeSamples` using external references `{ $ref: './snippets/<lang>/<operationId>.<ext>' }` pointing to real example files kept in `spec/snippets/` so snippets stay maintainable and never drift.

### 7.2 `spec/fixtures/`
Canonical **synthetic JSON fixture files** derived from the official `https://doodstream.com/api-docs` examples (no live API credentials committed or required), shared across every SDK's offline contract test suite:
- Happy-path response fixtures for all 21 endpoints.
- Edge-case / quirk fixtures:
  - `error_rate_limit_429_string_status.json` (`{"msg":"Too Many Requests","status":"429"}`)
  - `error_invalid_key_403.json`
  - `error_not_found_404.json`
  - `account_stats_empty_object.json` (`"Not enough reports data"` + `"result": {}`)
  - `account_info_premium_typo_and_string_storage.json` (`premim_expire`, string `storage_left`)
  - `account_info_unlimited_storage.json` (`"storage_left": "unlimited"`)
  - `folder_rename_string_true.json` (`"result": "true"`)
  - `folder_list_only_folders_missing_files.json` (`files` omitted / `null`)
  - `file_list_public_field.json` (contains `"public": "1"`)
  - `search_videos_live_array.json` and `search_videos_doc_string_true.json`
  - `upload_cdn_html_error.txt` (non-JSON HTML body from CDN error)

### 7.3 `docs/api/index.html` (Scalar UI)
- Loads pinned ESM bundle from jsDelivr: `https://cdn.jsdelivr.net/npm/@scalar/api-reference@1.89.0/esm.js`.
- Configuration:
  - `url: './openapi.yaml'`
  - `theme: 'default'`, `layout: 'modern'`
  - `showDeveloperTools: 'never'`
  - `agent: { disabled: true }`
  - `telemetry: false`
  - `hideTestRequestButton: true` *(default — prevents user `?key=` credentials from being routed through a third-party CORS proxy)*
- Documented opt-in section in `docs/api/README.md` showing how maintainers can deploy a self-hosted Scalar Go proxy (`projects/proxy-scalar-com`) and set `proxyUrl` if live browser Try-It requests are wanted.
- `.github/workflows/docs-pages.yml` builds the GitHub Pages artifact by copying `docs/api/index.html`, `spec/openapi.yaml`, and `spec/snippets/` into the publish directory — zero duplicated spec files committed to git.

### 7.4 `spec/codegen/`
- OpenAPI Generator (`openapitools.json` + generator config scripts) and Microsoft Kiota configuration templates plus `spec/codegen/README.md` explaining how developers in unlisted languages can generate clients from `spec/openapi.yaml`.
- Includes explicit notes warning about DoodStream's two-step upload server POST and quirk normalizations so generated-client users know what to wrap.

---

## 8. Monorepo Structure, Milestones & Verification Strategy

### 8.1 Target Monorepo Layout
```text
DoodStream/
├── .github/workflows/
│   ├── ci-spec.yml          # OpenAPI 3.1 validation + $ref & fixture checks
│   ├── docs-pages.yml       # Bundles Scalar UI + spec/openapi.yaml + spec/snippets/ to Pages
│   └── ci-sdks.yml          # Per-SDK build/lint/test jobs pinned to Jan 2027 LTS matrix
├── docs/
│   ├── api/
│   │   ├── index.html       # Static Scalar UI (@scalar/api-reference@1.89.0)
│   │   └── README.md        # Hosting & self-hosted Scalar proxy guidance
│   └── superpowers/specs/
│       └── 2027-01-01-doodstream-sdk-design.md
├── spec/
│   ├── openapi.yaml         # Canonical OpenAPI 3.1.0 specification
│   ├── fixtures/            # Shared JSON contract fixtures (all 21 endpoints + quirks)
│   ├── snippets/            # Real per-language code samples referenced via $ref
│   └── codegen/             # OpenAPI Generator & Kiota configs for long-tail languages
├── sdks/
│   ├── csharp/              # DoodStream.Sdk (.NET 10 LTS + .NET 11 STS)
│   ├── typescript/          # @msolimanacc/doodstream-sdk (Node 26 LTS + RN 0.89 / Expo 58 + Web)
│   ├── python/              # doodstream-sdk (Python 3.12–3.15)
│   ├── go/                  # github.com/msolimanacc/DoodStream/sdks/go (Go 1.26–1.27)
│   ├── java/                # io.github.msolimanacc:doodstream-sdk (Java 21 & 25 LTS)
│   ├── php/                 # msolimanacc/doodstream-sdk (PHP 8.4–8.6)
│   ├── rust/                # doodstream-sdk (Rust 2024 edition, MSRV 1.85)
│   ├── ruby/                # doodstream-sdk (Ruby 3.4–4.1)
│   ├── elixir/              # doodstream_sdk (Elixir 1.18–1.20 / OTP 27–29)
│   ├── kotlin/              # io.github.msolimanacc:doodstream-sdk-kotlin (Full KMP: Android / JVM / Darwin)
│   ├── swift/               # DoodStreamSDK (Swift 6.4, Apple + Linux)
│   └── dart/                # doodstream_sdk (Pure Dart / Flutter)
├── LICENSE.txt
└── README.md                # Multi-language hub with install links, architecture & docs link
```

*Legacy C# cleanup:* Legacy root `DoodStream/`, `DoodStream.Console/`, and `DoodStream.sln` are removed during **Milestone 2** once `sdks/csharp/` builds and passes all tests (v1.0.1 remains preserved in git history/tags).

### 8.2 Sequential Milestones
1. **Milestone 1 — Spec, Contract Fixtures & Scalar Docs**
   - Author `spec/openapi.yaml`, `spec/fixtures/`, starter `spec/snippets/` (cURL baseline + placeholders updated as each SDK lands), `spec/codegen/`, `docs/api/index.html`, `docs/api/README.md`, `.github/workflows/ci-spec.yml`, `.github/workflows/docs-pages.yml`, and root `README.md` hub.
2. **Milestone 2 — Tier-1 Backend SDKs**
   - Implement `sdks/csharp/`, `sdks/typescript/`, `sdks/python/`, and `sdks/go/`, remove legacy root v1 C# files, add corresponding Scalar `spec/snippets/` and `ci-sdks.yml` jobs.
3. **Milestone 3 — Extended Backend SDKs**
   - Implement `sdks/java/`, `sdks/php/`, `sdks/rust/`, `sdks/ruby/`, and `sdks/elixir/`, plus Scalar snippets and `ci-sdks.yml` jobs.
4. **Milestone 4 — Native Mobile SDKs**
   - Implement `sdks/kotlin/`, `sdks/swift/`, and `sdks/dart/`, plus Scalar snippets and `ci-sdks.yml` jobs.

### 8.3 Verification Strategy
- Every SDK must include a complete **offline unit/contract test suite** driven by mocked HTTP transport (no live DoodStream credentials required) covering:
  - All 21 HTTP operations and request URL/query formatting (including strict URL encoding).
  - High-level two-step streaming multipart upload (`uploadFile`) and low-level helpers (`getUploadServer`, `uploadToServer`), confirming streaming body formatting and `api_key`/`fld_id` fields.
  - All 3 Extras builders and `buildEmbedUrl` (including normalization of `"xxx"`, `"/e/xxx"`, and full URLs, with zero network calls).
  - All 7 upstream quirk normalizations loaded from `spec/fixtures/`.
  - Validation errors thrown before network I/O.
  - HTTP `429` / API-level `429` retry on all endpoints, transient `5xx` retry **only** on idempotent read endpoints (never on mutating GETs or upload POST), and skipping retries for non-seekable upload streams — using exponential backoff + jitter, `Retry-After` handling, and an injected clock/sleeper.
  - API key redaction in exception messages and debug strings.
- **Local sandbox vs. CI verification:** Run builds/tests locally for every toolchain installed in the dev VM (noting where local versions lag the Jan 2027 targets — e.g., local container has .NET 10, Java 21, Python 3.12, Node 22, Go 1.24, PHP 8.3, Rust 1.100, Ruby 3.2; Elixir, Kotlin/Android, Swift, and Dart are verified via `.github/workflows/ci-sdks.yml`, including `macos-latest` runners for Kotlin Apple Darwin targets and Swift Apple platforms).

---

## 9. Designer's Calls (Please Verify)

- **C# v2 clean break:** Replace legacy v1.0.1 classes (`AccountAPI`, `ManageFileAPI`, etc.) with the clean v2 `DoodStreamClient` architecture in Milestone 2; v1 stays available in git history.
- **Package coordinates (confirmed):** NuGet uses `DoodStream.Sdk`, TypeScript uses `@msolimanacc/doodstream-sdk`, PHP uses `msolimanacc/doodstream-sdk`, Java/Kotlin use `io.github.msolimanacc:doodstream-sdk` / `doodstream-sdk-kotlin`, Go uses `github.com/msolimanacc/DoodStream/sdks/go`, Swift uses `DoodStreamSDK`, and Python/Rust/Ruby/Elixir/Dart use `doodstream-sdk` / `doodstream_sdk`.
- **Full Kotlin Multiplatform targets (confirmed):** `sdks/kotlin/` targets `android` (`com.android.kotlin.multiplatform.library`), `jvm`, `iosArm64`, `iosSimulatorArm64`, and `macosArm64`, using OkHttp/Darwin engines and `expect`/`actual` (or `kotlinx-io`) streaming multipart upload in `commonMain`, with Apple targets verified on `macos-latest` in CI.
- **Initial version `1.0.0` across all 12 new packages:** All 12 new SDKs launch at `1.0.0` (so Go stays cleanly at `github.com/msolimanacc/DoodStream/sdks/go` with no `/v2` import suffix).
- **Unwrapped return models (`T`):** Service methods return normalized domain models directly (`AccountInfo`, `FileListPage`, `bool`, etc.) rather than wrapping every call in `ApiResponse<T>`. Envelope metadata (`msg`, `status`, `server_time`) surfaces on errors (`ApiError`) and on `RemoteUploadActionResult`.
- **Normalized scalar types:** `int64` for counts/sizes/durations/slots, `bool` for `canplay`/`public`, exact decimal `string` for monetary values, `storageLeft: int64?` + `isStorageUnlimited: bool` for `storage_left`, and opaque `string` for IDs/codes and timezone-less timestamps.
- **Synthetic doc-derived fixtures:** `spec/fixtures/` derives from the official `https://doodstream.com/api-docs` examples plus documented edge cases (no live API credentials needed).
- **Idempotency-safe retry defaults:** `maxRetries = 3`, exponential backoff (`500ms` base delay + jitter). Retries `429` on all endpoints (reusing the same `uploadServerUrl` for replayable upload sources only — never buffering non-seekable streams), and retries transient `5xx` only on idempotent read endpoints. Client-side 10 req/s throttling is opt-in (off by default).
- **TypeScript / React Native upload surface:** Core `"."` export accepts `Blob | File | Uint8Array | ReadableStream<Uint8Array>` plus an optional prebuilt `FormData` passthrough (covering bare RN `{ uri, name, type }` without a native module); Node path streaming lives in `"./node"`.
- **Extras URL builder behavior:** Rejects passing both `subtitles` and `subtitleJsonUrl` simultaneously with `ValidationError`, and extracts the file code from any full mirror embed URL to rewrite the origin to the configured `embedBaseUrl`.
- **Scalar UI defaults to `hideTestRequestButton: true`:** Protects developer `?key=` API keys from being sent through a third-party CORS proxy on static GitHub Pages. Self-hosted Scalar Go proxy setup is documented as opt-in.
- **Timeout defaults:** `30s` for standard API requests, `10m` for multipart video uploads.
- **`ExtrasService` is pure/zero-network:** Eliminates the v1 blocking HTTP call in `ManageExtraAPI`'s constructor.
- **CI-backed LTS verification:** Toolchains newer than or absent from the dev container are verified via pinned GitHub Actions matrices in `.github/workflows/ci-sdks.yml`, paired with local test runs wherever installed.

---

## 10. What's Left to the Builder

Builders implementing Milestones 1–4 may freely decide without re-asking:
- Exact internal file/directory splitting within each SDK's `domain/`, `infrastructure/`, and `application/` layers according to language idiom.
- Exact test helper utilities and mock server wiring inside each SDK.
- Exact GitHub Actions runner caching and action minor-version pins, provided every verified January 2027 LTS target in Section 6 is exercised.
- Exact Scalar custom CSS polish and root `README.md` badge formatting.
