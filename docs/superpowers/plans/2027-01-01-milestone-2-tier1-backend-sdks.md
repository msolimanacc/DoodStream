# Milestone 2: Tier-1 Backend SDKs (C#, TypeScript, Python, Go) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Ship four production-grade, clean-architecture Tier-1 backend SDKs (`DoodStream.Sdk` for .NET 10/11, `@msolimanacc/doodstream-sdk` for Node 24/26 + RN 0.89/Expo 58 + Web, `doodstream-sdk` for Python 3.12–3.15 sync+async, and `github.com/msolimanacc/DoodStream/sdks/go` for Go 1.26–1.27), remove the legacy root v1 C# files, wire 84 Scalar code snippets into `spec/openapi.yaml`, add `.github/workflows/ci-sdks.yml`, and update root `README.md`.

**Architecture:** Every SDK implements the identical Clean Architecture dependency rule (`Application/Services` → `Domain` ← `Infrastructure/Transport`, wired by `DoodStreamClient` composition root), passes an offline contract suite loading the 33 canonical fixtures from `spec/fixtures/`, and normalizes all 7 upstream DoodStream wire quirks plus idempotency-safe `429`/`5xx` retries and API-key redaction.

**Tech Stack:** C# 14 / .NET 10 LTS (`System.Text.Json`, `Microsoft.Extensions.Http 10.0.16`, `xunit.v3 4.0.4`), TypeScript 7.1 / Node 26 LTS (Web `fetch`, zero `node:*` in `"."`, `"./node"` subpath, `vitest 5.1.2`), Python 3.12–3.15 (`httpx 0.29.0`, `pydantic 2.14.4`, `pytest 9.2.0`), Go 1.26–1.27 (zero external deps, `net/http`, `io.Pipe` + `mime/multipart`, `httptest`), GitHub Actions.

**Spec:** `docs/superpowers/specs/2027-01-01-doodstream-sdk-design.md`

## Global Constraints

- Default `baseUrl`: `"https://doodapi.co/api"` (trailing slash stripped); default `embedBaseUrl`: `"https://dood.so"` (trailing slash stripped); default timeouts: `30s` standard API / `10m` upload; default retry policy: `maxRetries = 3`, `baseDelay = 500ms` + exponential backoff + jitter, honoring `Retry-After` (seconds or HTTP-date); optional client-side 10 req/s rate-limiter hook disabled by default.
- Exact return contract: every one of the 21 HTTP service methods returns its unwrapped normalized model `T` directly (envelope metadata `msg`, `status`, `server_time` is verified on every call and surfaced on `ApiError` and `RemoteUploadActionResult`).
- Exact 21 HTTP operations across 6 services:
  - `AccountService` (3): `GET /account/info`, `GET /account/stats` (`last?`, `from_date?`, `to_date?`), `GET /dmca/list` (`per_page?`, `page?`)
  - `UploadService` (3 + high-level helper): `GET /upload/server`, `POST {uploadServerUrl}?{api_key}` (multipart `api_key`, `file`, optional `fld_id`), `GET /file/clone` (`file_code`, `fld_id?`), plus `uploadFile(...)` chaining steps 4 + 5
  - `RemoteUploadService` (5 + convenience helpers): `GET /upload/url`, `GET /urlupload/list`, `GET /urlupload/status`, `GET /urlupload/slots`, `GET /urlupload/actions` (`restartErrors`, `clearErrors`, `clearAll`, `deleteTransfer`, `performActions`)
  - `FolderService` (3): `GET /folder/create`, `GET /folder/rename`, `GET /folder/list` (`fld_id` default `"0"`, `only_folders?` bool → `0|1`)
  - `FileService` (7): `GET /file/list` (`page?`, `per_page?` `1..200`, `fld_id?`, `created?`), `GET /file/check` (single or list joined with `,`), `GET /file/info` (single or list joined with `,`), `GET /file/image` (single or list joined with `,`), `GET /file/rename`, `GET /file/move` (`fld_id` `"0"` for root), `GET /search/videos`
- Exact scalar type rules: IDs/codes = `string` (accepting `file_code`/`filecode`, `fld_id`/`folder_id`, `protected_dl`/`protected_download`); counts/sizes/durations/slots = `int64` / JS safe `number` (parsed from int or numeric string); flags (`canplay`, `public`) = `bool`; monetary amounts (`balance`, `profit_views`, `profit_total`) = exact decimal `string`; `storage_left` = `storageLeft: int64?` + `isStorageUnlimited: bool`; timezone-less timestamps = `string` (nullable when `""`); `created` filter accepts `"YYYY-MM-DD HH:MM:SS"` or non-negative int minutes ago.
- All 7 upstream quirk normalizations: (1) string-or-int envelope `status`, (2) non-200 API `status` inside HTTP 200 mapped to `AuthenticationError` (`401`/`403` or invalid-key msg), `RateLimitError` (`429`), `NotFoundError` (`404`), `ApiError` (other), (3) `account/stats` `"Not enough reports data"` + `"result": {}` → `[]`, (4) `premim_expire` → `premiumExpire` (fallback `premium_expire`) and `storage_left: "unlimited"`, (5) string booleans `"true"`/`"false"` → native `bool`, (6) reserved keyword `"public"` → `isPublic`/`is_public`/`IsPublic`, (7) `search/videos` array or `"true"`/`{}`/`""`/`null` → `[]`; plus `folder/list` omitted/`null` `files`/`folders` → `[]`, and non-JSON HTML upload CDN error → `ApiError` with HTTP status + truncated key-redacted body snippet.
- Idempotency-safe retry matrix:
  - HTTP `429` and API-level `429`: retried on ALL endpoints; `POST {uploadServerUrl}` retried ONLY for replayable sources (file path or stream-factory callback), reusing the same `uploadServerUrl` (NEVER buffering non-seekable streams into RAM).
  - Transient `5xx`: retried ONLY on the 13 idempotent read endpoints (`account/info`, `account/stats`, `dmca/list`, `upload/server`, `urlupload/list`, `urlupload/status`, `urlupload/slots`, `folder/list`, `file/list`, `file/check`, `file/info`, `file/image`, `search/videos`). NEVER auto-retried on mutating GETs (`folder/create`, `folder/rename`, `file/rename`, `file/move`, `file/clone`, `upload/url`, `urlupload/actions`) or `POST {uploadServerUrl}`.
- Strict API-key redaction in exception messages, logs, and `toString()`/`Debug` output (masking both `key=...` and `api_key=...` and bare `?{api_key}` on upload server URLs).
- Pure zero-network `ExtrasService` (`buildRemoteSplashUrl`, `buildRemoteSubtitlesUrl`, `buildRemoteSubtitleJsonUrl`, `buildEmbedUrl`): accepts bare code, `"/e/xxx"`, or full mirror URL, extracts the file code, rewrites origin to configured `embedBaseUrl`, throws `ValidationError` if both `subtitles` and `subtitleJsonUrl` are supplied.
- Initial version `1.0.0` across all 4 SDKs (Go module stays `github.com/msolimanacc/DoodStream/sdks/go`, no `/v2` suffix).
- Legacy root `DoodStream/`, `DoodStream.Console/`, and `DoodStream.sln` are removed in Task 1 ONLY after `sdks/csharp/` passes `dotnet test`.
- Local sandbox runtimes vs Jan 2027 CI matrix: container has `.NET 10.0.115`, `Python 3.12.16` + `uv 0.13.9`, `Node v22.23.5`, and `Go 1.24.3`. CI (`.github/workflows/ci-sdks.yml`) pins `.NET 10.0.x & 11.0.x`, `Node 24.x & 26.x`, `Python 3.12–3.15`, and `Go 1.26.x & 1.27.x`. Do not fail local verification on newer runtime minor versions: for TypeScript keep `engines: { "node": ">=24" }` and run local installs with `--engine-strict=false` if needed; for Go declare `go 1.26` in `go.mod` only if `GOTOOLCHAIN=auto` works locally, otherwise record the local `go 1.24` toolchain test result explicitly and pin `go 1.26`/`1.27` in CI.

## Review Focus

1. **Non-seekable streaming upload buffering or unsafe retry:** Buffering a video stream into RAM to enable `429` retries violates the streaming anti-goal; retrying a consumed one-shot stream silently uploads 0 bytes. *(Pinned by non-seekable vs replayable factory `429` upload tests in Tasks 1–4.)*
2. **Mutating GET endpoints accidentally retried on `5xx`:** Because DoodStream uses `GET` for `folder/create`, `file/clone`, `upload/url`, and `urlupload/actions`, naive HTTP-method-based retry (`if method == GET`) duplicates folders/clones/transfers on `503`. *(Pinned by explicit `503` no-retry assertions on mutating GETs and retry assertions on idempotent GETs in Tasks 1–4.)*
3. **Accidental `node:*` import leaking into `@msolimanacc/doodstream-sdk` `"."` entry point:** Breaks Metro bundler on React Native 0.89 / Expo SDK 58 and browsers. *(Pinned by static scan of built `"."` bundle + prebuilt `FormData` passthrough test in Task 2.)*
4. **API key leaking via URL in network/parse/CDN-HTML error messages:** Echoing raw `HttpClient`/`fetch`/`httpx`/`net/http` error strings or upload URLs exposes `?key=...` or `?{api_key}`. *(Pinned by redaction assertions across config `ToString`/`toString`/`__repr__`/`String`, HTTP `403`/`429`/`502` HTML errors, and network failures in Tasks 1–4.)*
5. **Broken Scalar `$ref` paths or missing SDK snippets across all 21 operations:** Adding 4 languages × 21 snippets (84 files) multiplies `$ref` drift risk in `spec/openapi.yaml` and `_site/` Pages staging. *(Pinned by expanded `spec/tests/test_openapi.py` and `spec/tests/test_scalar_docs.py` in Task 5.)*

---

## File Structure

- `sdks/csharp/` — `DoodStream.Sdk.sln`, `src/DoodStream.Sdk/` (`DoodStream.Sdk.csproj`, `Domain/`, `Infrastructure/`, `Application/`, `DoodStreamClient.cs`, `ServiceCollectionExtensions.cs`), `tests/DoodStream.Sdk.Tests/`, `README.md`. *(Removes legacy root `DoodStream/`, `DoodStream.Console/`, `DoodStream.sln` after GREEN tests.)*
- `sdks/typescript/` — `package.json` (`"."` & `"./node"` exports), `tsconfig.json`, `tsup.config.ts` (or `tsc` dual build), `src/` (`domain/`, `infrastructure/`, `application/`, `client.ts`, `index.ts`, `node.ts`), `tests/`, `README.md`.
- `sdks/python/` — `pyproject.toml`, `src/doodstream_sdk/` (`domain/`, `infrastructure/`, `application/`, `client.py`, `async_client.py`, `__init__.py`), `tests/`, `README.md`.
- `sdks/go/` — `go.mod`, `domain/`, `infrastructure/`, `application/`, `client.go`, `options.go`, `client_test.go`, `README.md`.
- `spec/snippets/{csharp,typescript,python,go}/<operationId>.{cs,ts,py,go}` (84 files) + updated `spec/openapi.yaml`, `spec/snippets/README.md`, `spec/tests/test_openapi.py`, `spec/tests/test_scalar_docs.py`.
- `.github/workflows/ci-sdks.yml`, updated `.github/workflows/ci-spec.yml`, `.github/workflows/docs-pages.yml`, `spec/tests/test_workflows.py`, `spec/tests/test_fixtures.py`, `spec/codegen/README.md`, and root `README.md`.

---

### Task 1: C# / .NET 10 LTS SDK (`sdks/csharp/`, `DoodStream.Sdk`) + Legacy v1 Cleanup

**Files:**
- Create: `sdks/csharp/DoodStream.Sdk.sln`
- Create: `sdks/csharp/src/DoodStream.Sdk/DoodStream.Sdk.csproj`
- Create: `sdks/csharp/src/DoodStream.Sdk/Domain/*.cs` (`DoodStreamConfig.cs`, `RetryPolicy.cs`, `Exceptions.cs`, `Models.cs`, `IHttpTransport.cs`, `IClock.cs`)
- Create: `sdks/csharp/src/DoodStream.Sdk/Infrastructure/*.cs` (`ApiKeyRedactor.cs`, `DoodStreamJson.cs`, `HttpDoodStreamTransport.cs`, `RetryingHttpTransport.cs`)
- Create: `sdks/csharp/src/DoodStream.Sdk/Application/*.cs` (`AccountService.cs`, `UploadService.cs`, `RemoteUploadService.cs`, `FolderService.cs`, `FileService.cs`, `ExtrasService.cs`)
- Create: `sdks/csharp/src/DoodStream.Sdk/DoodStreamClient.cs`
- Create: `sdks/csharp/src/DoodStream.Sdk/ServiceCollectionExtensions.cs`
- Create: `sdks/csharp/README.md`
- Test: `sdks/csharp/tests/DoodStream.Sdk.Tests/DoodStream.Sdk.Tests.csproj` + `ContractTests.cs`, `RetryAndRedactionTests.cs`, `UploadStreamingTests.cs`, `ExtrasAndValidationTests.cs`
- Delete (Step 5 ONLY, after `dotnet test` passes): `DoodStream/`, `DoodStream.Console/`, `DoodStream.sln`

**Interfaces:**
- Consumes: Canonical 33 fixtures from `../../../../../spec/fixtures/` (relative from test bin output, resolved reliably via MSBuild copy or `AppContext.BaseDirectory` repo-root walk).
- Produces (`namespace DoodStream.Sdk`):
  - `sealed class DoodStreamClient : IDisposable` with properties `Account`, `Upload`, `RemoteUpload`, `Folders`, `Files`, `Extras`
  - `services.AddDoodStream(Action<DoodStreamConfig> configure)` (`Microsoft.Extensions.DependencyInjection` via `IHttpClientFactory`)
  - All async methods accept `CancellationToken cancellationToken = default` and return unwrapped records (`Task<AccountInfo>`, `Task<IReadOnlyList<AccountStat>>`, `Task<bool>`, etc.)
  - `UploadService.UploadFileAsync(string filePath, string? folderId = null, CancellationToken ct = default)`, `UploadFileAsync(Stream stream, string fileName, string? folderId = null, CancellationToken ct = default)`, and `UploadFileAsync(Func<Stream> streamFactory, string fileName, string? folderId = null, CancellationToken ct = default)` (plus `GetUploadServerAsync`, `UploadToServerAsync`)
  - `ExtrasService` zero-network methods: `BuildRemoteSplashUrl`, `BuildRemoteSubtitlesUrl`, `BuildRemoteSubtitleJsonUrl`, `BuildEmbedUrl`
  - `DoodStreamConfig` with redacted `ToString()`, `ApiKey`, `BaseUrl`, `EmbedBaseUrl`, `Timeout`, `UploadTimeout`, `RetryPolicy`, `UserAgent`
  - Exception hierarchy: `DoodStreamException` → `ValidationException`, `AuthenticationException`, `RateLimitException` (`RetryAfter`), `NotFoundException`, `ApiException` (`Status`, `ApiMessage`, `ServerTime`), `NetworkException`
  - Package metadata: `<PackageId>DoodStream.Sdk</PackageId>`, `<Version>1.0.0</Version>`, `<TargetFramework>net10.0</TargetFramework>`, zero `Newtonsoft.Json` reference

- [ ] **Step 1: Scaffold solution, library, and `xunit.v3` test project and write failing contract tests**

Create `DoodStream.Sdk.sln`, `DoodStream.Sdk.csproj` (`net10.0`, `Microsoft.Extensions.Http` `10.0.16`, `System.Text.Json` in-box), and `DoodStream.Sdk.Tests.csproj` (`xunit.v3` `4.0.4` or latest `4.x` compatible with installed SDK; fall back to `xunit` `2.9.3` only if NuGet restore fails offline). Write failing tests asserting:
- All 21 HTTP operations request paths, URL-encoded query parameters, and parsed fixture DTOs (`spec/fixtures/*.json`).
- `account/info` (`premim_expire`, `storage_left` int / string / `"unlimited"`), `account/stats` (`{}` → `[]`), `folder/rename` (`"true"` → `true`), `folder/list` (`only_folders=1` missing `files` → `[]`), `file/list` (`public` → `IsPublic`), `search/videos` (live array + `"true"` → `[]`), `error_rate_limit_429_string_status.json`, `error_invalid_key_403.json`, `error_not_found_404.json`, `upload_cdn_html_error.txt` (`ApiException` with HTTP `502` and redacted snippet).
- `UploadStreamingTests`: `StreamContent` multipart contains `api_key`, `file`, optional `fld_id` and hits `{uploadServerUrl}?{api_key}`; non-seekable `Stream` is NOT retried on `429` and is NOT buffered; `Func<Stream>` / file path IS retried on `429` reusing the same `uploadServerUrl`.
- `RetryAndRedactionTests`: `429` retried on mutating GET; `503` retried on idempotent GET (`account/info`), NOT retried on mutating GET (`folder/create`, `file/clone`, `upload/url`, `urlupload/actions`) or upload POST; `Retry-After` honored with fake `IClock`; `DoodStreamConfig.ToString()` and every exception message mask the API key (`key=`, `api_key=`, `?{api_key}`).
- `ExtrasAndValidationTests`: `BuildRemoteSplashUrl`, `BuildRemoteSubtitlesUrl`, `BuildRemoteSubtitleJsonUrl`, `BuildEmbedUrl` normalize bare code / `"/e/xxx"` / `"https://dood.re/e/xxx"` to configured `EmbedBaseUrl` with zero HTTP calls; passing both `Subtitles` and `SubtitleJsonUrl` throws `ValidationException`; invalid `perPage` (`0`, `201`), negative `created`, empty `fileCode`, invalid `from_date` throw `ValidationException` before HTTP I/O.

- [ ] **Step 2: Run tests to verify RED**

Run: `dotnet test sdks/csharp/DoodStream.Sdk.sln`
Expected: FAIL (missing domain/infrastructure/application types).

- [ ] **Step 3: Implement Clean Architecture layers, `DoodStreamClient`, `ServiceCollectionExtensions`, and `sdks/csharp/README.md`**

Implement `Domain/`, `Infrastructure/`, `Application/`, `DoodStreamClient.cs`, and `ServiceCollectionExtensions.cs` adhering strictly to Global Constraints (custom `System.Text.Json` converters for string-or-int `status`, numeric-or-string `int64`, `bool`, `storage_left`, `premim_expire`/`premium_expire`, `file_code`/`filecode`, `fld_id`/`folder_id`, `protected_dl`/`protected_download`, and `search/videos` polymorphic `result`).

- [ ] **Step 4: Run tests to verify GREEN**

Run: `dotnet test sdks/csharp/DoodStream.Sdk.sln -c Release`
Expected: PASS (0 failed, 0 warnings).

- [ ] **Step 5: Remove legacy root v1 C# files and re-verify `dotnet test` + `spec/tests`**

```bash
git rm -r DoodStream DoodStream.Console DoodStream.sln
dotnet test sdks/csharp/DoodStream.Sdk.sln -c Release
```
Expected: PASS.

- [ ] **Step 6: Commit**

```bash
git add sdks/csharp/
git commit -m "feat(csharp): add .NET 10 LTS DoodStream.Sdk and remove legacy v1 library"
```

---

### Task 2: TypeScript / Node 26 LTS + RN/Expo + Web SDK (`sdks/typescript/`, `@msolimanacc/doodstream-sdk`)

**Files:**
- Create: `sdks/typescript/package.json`
- Create: `sdks/typescript/tsconfig.json`
- Create: `sdks/typescript/src/domain/{config,errors,models,ports}.ts`
- Create: `sdks/typescript/src/infrastructure/{redact,parsers,http-transport,retry-transport}.ts`
- Create: `sdks/typescript/src/application/{account,upload,remote-upload,folders,files,extras}-service.ts`
- Create: `sdks/typescript/src/client.ts`
- Create: `sdks/typescript/src/index.ts` *(zero `node:*` imports!)*
- Create: `sdks/typescript/src/node.ts` *(`uploadFileFromPath` streaming helper using `node:fs`)*
- Create: `sdks/typescript/README.md`
- Test: `sdks/typescript/tests/{contract,retry-redaction,upload-streaming,extras-validation,bundle-boundary}.test.ts`

**Interfaces:**
- Consumes: Canonical 33 fixtures from `../../spec/fixtures/`.
- Produces (`@msolimanacc/doodstream-sdk` v`1.0.0`):
  - `exports`: `{ ".": { types, import, default }, "./node": { types, import, default } }`
  - `engines`: `{ "node": ">=24" }`
  - `DoodStreamClient` with `.account`, `.upload`, `.remoteUpload`, `.folders`, `.files`, `.extras`
  - `DoodStreamConfig` accepts `apiKey`, `baseUrl?`, `embedBaseUrl?`, `timeoutMs?` (`30_000`), `uploadTimeoutMs?` (`600_000`), `retryPolicy?`, `userAgent?`, `fetch?`, `sleeper?`, `formDataFactory?`
  - `UploadService.uploadFile(input, options?)` accepts `Blob | File | Uint8Array | ReadableStream<Uint8Array>`, replayable `{ filename, getStream: () => ReadableStream<Uint8Array> }`, or prebuilt `FormData` passthrough (for bare RN `{ uri, name, type }`); `./node` exports `uploadFileFromPath(client, filePath, options?)` using `node:fs` `createReadStream` + `Readable.toWeb`
  - `ExtrasService` zero-network builders + `Error` subclasses matching Domain hierarchy
  - `tests/bundle-boundary.test.ts` asserts built `dist/index.js` contains zero `node:` imports / `require("fs")` / `Buffer` references

- [ ] **Step 1: Scaffold `package.json`/`tsconfig.json`, install devDependencies (`typescript`, `vitest`, `@types/node`), and write failing tests**

Cover all 21 operations, all 33 fixtures (via `readFileSync` in tests only), non-seekable `ReadableStream` vs replayable `getStream` `429` upload retry, prebuilt `FormData` passthrough without forcing `Content-Type` header, `503` idempotency matrix, `AbortController` timeout, API-key redaction (`toString()` + error messages), `ExtrasService` mirror-origin rewrite & conflict `ValidationError`, and `dist/index.js` zero-`node:*` scan.

- [ ] **Step 2: Run tests to verify RED**

Run: `npm --prefix sdks/typescript test` (using `--engine-strict=false` if local Node 22 warns on `>=24`)
Expected: FAIL (missing source modules).

- [ ] **Step 3: Implement Clean Architecture source files, `"."` and `"./node"` entry points, and `sdks/typescript/README.md`**

Use pure Web/WinterCG APIs (`fetch`, `URL`, `URLSearchParams`, `FormData`, `AbortController`, `setTimeout`) in `"."` — never set `Content-Type: multipart/form-data` manually when sending `FormData`. Keep `node:fs` / `node:path` / `node:stream` strictly inside `src/node.ts`.

- [ ] **Step 4: Build and run tests to verify GREEN**

Run: `npm --prefix sdks/typescript run build && npm --prefix sdks/typescript test`
Expected: PASS (all tests green, `dist/index.js` zero `node:*` verified).

- [ ] **Step 5: Commit**

```bash
git add sdks/typescript/
git commit -m "feat(typescript): add @msolimanacc/doodstream-sdk with Node, RN/Expo & Web support"
```

---

### Task 3: Python 3.12–3.15 SDK (`sdks/python/`, `doodstream-sdk`)

**Files:**
- Create: `sdks/python/pyproject.toml`
- Create: `sdks/python/src/doodstream_sdk/domain/{config,errors,models,ports}.py`
- Create: `sdks/python/src/doodstream_sdk/infrastructure/{redact,parsers,http_transport,retry_transport}.py`
- Create: `sdks/python/src/doodstream_sdk/application/{account,upload,remote_upload,folders,files,extras}_service.py`
- Create: `sdks/python/src/doodstream_sdk/{client,async_client,__init__}.py`
- Create: `sdks/python/README.md`
- Test: `sdks/python/tests/{test_contract,test_async_client,test_retry_and_redaction,test_upload_streaming,test_extras_and_validation}.py`

**Interfaces:**
- Consumes: Canonical 33 fixtures from `../../spec/fixtures/`.
- Produces (`doodstream-sdk` v`1.0.0`, `requires-python = ">=3.12"`):
  - `DoodStreamClient` (sync, context manager `__enter__`/`__exit__`, `.close()`) and `AsyncDoodStreamClient` (async, context manager `__aenter__`/`__aexit__`, `.aclose()`)
  - Properties on both: `.account`, `.upload`, `.remote_upload`, `.folders`, `.files`, `.extras`
  - Pydantic v2 frozen models (`model_config = ConfigDict(frozen=True)`)
  - Streaming uploads: `file_path: str | Path`, `file_obj: IO[bytes]`, or `stream_factory: Callable[[], IO[bytes]]` (plus async equivalents)
  - Injectable `httpx.BaseTransport` / `httpx.AsyncBaseTransport` and `sleeper` for deterministic offline testing
  - `DoodStreamConfig` with redacted `__repr__` / `__str__`

- [ ] **Step 1: Create `pyproject.toml` (`httpx>=0.29.0`, `pydantic>=2.14.4`, `pytest>=9.2.0` + `pytest-asyncio`) and write failing tests**

Cover all 21 operations and all 33 fixtures for sync `DoodStreamClient`, key endpoints + retry + streaming for `AsyncDoodStreamClient`, non-seekable `IO[bytes]` vs replayable `stream_factory` / file path `429` upload retry, `503` idempotency matrix, API-key redaction, and `ExtrasService` + validation checks.

- [ ] **Step 2: Run `pytest` to verify RED**

Run: `uv --directory sdks/python run pytest -v` (or local virtualenv `pytest -v` if offline cache needed)
Expected: FAIL (`ModuleNotFoundError: No module named 'doodstream_sdk'`).

- [ ] **Step 3: Implement Clean Architecture package modules and `sdks/python/README.md`**

Avoid code duplication by placing pure request-building, validation, quirk-parsing, redaction, and `ExtrasService` logic in shared domain/infrastructure helpers reused by both sync and async transports/services.

- [ ] **Step 4: Run `pytest` to verify GREEN**

Run: `uv --directory sdks/python run pytest -v`
Expected: PASS (0 failures, clean output).

- [ ] **Step 5: Commit**

```bash
git add sdks/python/
git commit -m "feat(python): add sync and async doodstream-sdk (Pydantic v2 + httpx)"
```

---

### Task 4: Go 1.26–1.27 SDK (`sdks/go/`, `github.com/msolimanacc/DoodStream/sdks/go`)

**Files:**
- Create: `sdks/go/go.mod` *(zero external dependencies; no `/v2` suffix)*
- Create: `sdks/go/domain/{config,errors,models,ports}.go`
- Create: `sdks/go/infrastructure/{redact,parsers,http_transport,retry_transport}.go`
- Create: `sdks/go/application/{account,upload,remote_upload,folders,files,extras}_service.go`
- Create: `sdks/go/{client,options}.go`
- Create: `sdks/go/README.md`
- Test: `sdks/go/{contract_test,retry_redaction_test,upload_streaming_test,extras_validation_test}.go`

**Interfaces:**
- Consumes: Canonical 33 fixtures from `../../spec/fixtures/`.
- Produces (`package doodstream`, module `github.com/msolimanacc/DoodStream/sdks/go`, v`1.0.0`):
  - `NewClient(apiKey string, opts ...Option) (*Client, error)` with functional options: `WithBaseURL`, `WithEmbedBaseURL`, `WithHTTPClient`, `WithTimeout`, `WithUploadTimeout`, `WithRetryPolicy`, `WithUserAgent`, `WithSleeper`
  - Fields/accessors: `Account`, `Upload`, `RemoteUpload`, `Folders`, `Files`, `Extras`
  - `context.Context` as first argument on every HTTP method
  - Streaming uploads via `io.Pipe` + `mime/multipart`: `UploadFileFromPath(ctx, path, folderID)`, `UploadFile(ctx, filename, r io.Reader, folderID)` (non-replayable — no `429` retry), `UploadFileReplayable(ctx, filename, factory func() (io.ReadCloser, error), folderID)` (replayable on `429` reusing same `uploadServerUrl`)
  - Typed sentinel/struct errors supporting `errors.As` (`*ValidationError`, `*AuthenticationError`, `*RateLimitError`, `*NotFoundError`, `*APIError`, `*NetworkError`)
  - `Config.String()` and error strings redact `key=`, `api_key=`, and bare `?{api_key}`

- [ ] **Step 1: Create `go.mod` and write failing `httptest` test files**

Note on Go toolchain: if local `go 1.24.3` rejects `go 1.26` without downloading a toolchain, set `go 1.24` locally only if needed OR let `GOTOOLCHAIN=auto` verify; explicitly note which Go version executed locally vs `.github/workflows/ci-sdks.yml` (`1.26.x` & `1.27.x`). Write tests covering all 21 operations, all 33 fixtures, `io.Pipe` streaming multipart upload, non-seekable `io.Reader` vs replayable factory `429` retry, `503` idempotency matrix, `Retry-After`, API-key redaction, `ExtrasService`, and validation errors.

- [ ] **Step 2: Run tests to verify RED**

Run: `go test ./...` (Cwd: `sdks/go`)
Expected: FAIL (missing packages/types).

- [ ] **Step 3: Implement `domain/`, `infrastructure/`, `application/`, `client.go`, `options.go`, and `sdks/go/README.md`**

Zero external dependencies (`net/http`, `encoding/json`, `io.Pipe`, `mime/multipart`, `net/url`, `errors`, `context`). Ensure `io.Pipe` goroutine propagates `writer.CloseWithError` and avoids deadlocks on early HTTP rejection or context cancellation.

- [ ] **Step 4: Run `go test -race` and `go vet` to verify GREEN**

Run: `go vet ./... && go test -race -v ./...` (Cwd: `sdks/go`)
Expected: PASS (0 races, 0 failures).

- [ ] **Step 5: Commit**

```bash
git add sdks/go/
git commit -m "feat(go): add zero-dependency Go SDK with streaming io.Pipe uploads"
```

---

### Task 5: Tier-1 Scalar Code Snippets (`spec/snippets/{csharp,typescript,python,go}/`) & OpenAPI Wiring

**Files:**
- Create: `spec/snippets/csharp/<operationId>.cs` (21 files)
- Create: `spec/snippets/typescript/<operationId>.ts` (21 files)
- Create: `spec/snippets/python/<operationId>.py` (21 files)
- Create: `spec/snippets/go/<operationId>.go` (21 files)
- Modify: `spec/openapi.yaml` (append `csharp`, `typescript`, `python`, `go` `x-codeSamples` `$ref`s to all 21 operations)
- Modify: `spec/snippets/README.md`
- Modify: `spec/tests/test_openapi.py`
- Modify: `spec/tests/test_scalar_docs.py`

**Interfaces:**
- Consumes: Exact public APIs implemented in Tasks 1–4 (`DoodStreamClient` method/property names in C#, TS, Python, Go).
- Produces:
  - 84 real, idiomatic snippet files (reading API key from env var `DOODSTREAM_API_KEY`, zero hardcoded secrets).
  - Every operation in `spec/openapi.yaml` has 5 `$ref` `x-codeSamples`: `shell` (`cURL`), `csharp` (`C#`), `typescript` (`TypeScript`), `python` (`Python`), `go` (`Go`).

- [ ] **Step 1: Extend `spec/tests/test_openapi.py` and `spec/tests/test_scalar_docs.py` to require all 5 languages (105 `$ref` snippets) across all 21 operations and staged `_site/`**

Assert every operation exposes `x-codeSamples` for `{"shell", "csharp", "typescript", "python", "go"}`, every snippet file exists and is non-empty, contains `DOODSTREAM_API_KEY`, contains no secret literals, and resolves inside staged `_site/snippets/`.

- [ ] **Step 2: Run tests to verify RED**

Run: `python3 -m unittest spec/tests/test_openapi.py spec/tests/test_scalar_docs.py -v`
Expected: FAIL (missing `csharp`/`typescript`/`python`/`go` `x-codeSamples`).

- [ ] **Step 3: Author all 84 snippet files, wire `$ref`s in `spec/openapi.yaml`, and update `spec/snippets/README.md`**

Ensure every snippet matches the exact method signatures, option names, and imports built in Tasks 1–4.

- [ ] **Step 4: Run tests to verify GREEN**

Run: `python3 -m unittest spec/tests/test_openapi.py spec/tests/test_scalar_docs.py -v`
Expected: PASS (105/105 external `$ref`s resolve cleanly locally and in staged `_site/`).

- [ ] **Step 5: Commit**

```bash
git add spec/snippets/ spec/openapi.yaml spec/tests/test_openapi.py spec/tests/test_scalar_docs.py
git commit -m "feat(spec): add 84 Tier-1 SDK code snippets and wire into OpenAPI 3.1"
```

---

### Task 6: Tier-1 SDK CI Workflow, Root Hub README & Milestone 1 Deferred Polish

**Files:**
- Create: `.github/workflows/ci-sdks.yml`
- Modify: `.github/workflows/ci-spec.yml` *(bump `node-version` to `"24"`, pin `@redocly/cli@2`)*
- Modify: `.github/workflows/docs-pages.yml` *(add `spec/tests/_helpers.py` to `paths`, strip `$ref` fragments + check `is_relative_to` before `is_file`)*
- Modify: `spec/codegen/README.md` *(remove `Dart` from unlisted-languages parenthetical)*
- Modify: `spec/tests/test_fixtures.py` *(assert no orphan files in `spec/fixtures/` outside `manifest.json`)*
- Modify: `spec/tests/test_workflows.py` *(assert `ci-sdks.yml` covers `.NET 10/11`, `Node 24/26`, `Python 3.12–3.15`, `Go 1.26/1.27`)*
- Modify: `README.md` *(mark Milestone 2 complete with live relative links to `sdks/{csharp,typescript,python,go}/`, remove legacy `DoodStream/` note, fix `32 JSON + 1 HTML`, add trailing newline, enumerate 5 Kotlin KMP targets)*

**Interfaces:**
- Consumes: All 4 SDK directories from Tasks 1–4 and all workflows from Milestone 1.
- Produces: Complete `.github/workflows/ci-sdks.yml` (minimal `permissions: { contents: read }`, quoted `"on":`), updated `README.md`, polished Milestone 1 minor items, and green full `spec/tests` suite.

- [ ] **Step 1: Extend `spec/tests/test_workflows.py` and `spec/tests/test_fixtures.py` with failing assertions**

Test `ci-sdks.yml` exists, uses quoted `"on":`, sets `permissions: { contents: read }`, and exercises `10.0.x`/`11.0.x` (.NET), `24`/`26` (Node), `3.12`/`3.13`/`3.14`/`3.15` (Python), and `1.26`/`1.27` (Go). Add orphan-fixture assertion in `test_fixtures.py`.

- [ ] **Step 2: Run tests to verify RED**

Run: `python3 -m unittest spec/tests/test_workflows.py spec/tests/test_fixtures.py -v`
Expected: FAIL (missing `.github/workflows/ci-sdks.yml`).

- [ ] **Step 3: Implement `.github/workflows/ci-sdks.yml` and apply the targeted Milestone 1 cleanups + `README.md` updates**

Note: use `actions/checkout@v4` (or latest Node-24-ready major if desired; keep minimal permissions). Update `README.md` so C#, TypeScript, Python, and Go link directly to `sdks/<lang>/` and mark status **Milestone 2 ✅ Complete**.

- [ ] **Step 4: Run full Milestone 2 spec test discovery**

Run: `python3 -m unittest discover -s spec/tests -v`
Expected: PASS (0 failures, 0 warnings).

- [ ] **Step 5: Commit**

```bash
git add .github/workflows/ spec/codegen/README.md spec/tests/ README.md
git commit -m "ci(sdks): add Tier-1 LTS CI matrix, polish M1 docs, and update hub README"
```

---

## Self-Review Summary

- **Spec coverage:** Implements all 4 Milestone 2 SDKs (Spec §6.1 & §8.2), removes legacy v1 C# files cleanly after `dotnet test` passes, wires all 84 Tier-1 Scalar snippets into `spec/openapi.yaml`, ships `.github/workflows/ci-sdks.yml` targeting verified Jan 2027 LTS runtimes, and updates `README.md` + resolves the notable deferred Milestone 1 polish items.
- **Type & ID consistency:** All 21 HTTP operations, unwrapped return contracts, scalar types, 7 upstream quirk normalizers, idempotency-safe retry matrix, and API-key redaction match Spec §4–§9 verbatim across Tasks 1–6.
- **Review Focus coverage:** All 5 failure modes (non-seekable streaming retries, mutating GET `5xx` retries, `node:*` leaking into `"."`, API-key leakage, broken Scalar `$ref`s) are pinned by explicit tests.
- **Proportion:** Concise task contracts, interfaces, exact commands, and test assertions — no pasted implementation code transcripts.
