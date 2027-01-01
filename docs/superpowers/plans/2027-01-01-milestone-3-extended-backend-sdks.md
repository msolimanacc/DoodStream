# Milestone 3: Extended Backend SDKs (Java, PHP, Rust, Ruby, Elixir) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Ship five production-grade, clean-architecture extended backend SDKs (`io.github.msolimanacc:doodstream-sdk` for Java 21/25 LTS, `msolimanacc/doodstream-sdk` for PHP 8.4–8.6, `doodstream-sdk` for Rust 2024 edition, `doodstream-sdk` for Ruby 3.4–4.1, and `doodstream_sdk` for Elixir 1.18–1.20 / OTP 27–29), wire 105 new Scalar code snippets into `spec/openapi.yaml` (210 total), extend `.github/workflows/ci-sdks.yml`, and update root `README.md`.

**Architecture:** Identical hexagonal Clean Architecture (`Application/Services` → `Domain` ← `Infrastructure/Transport`, wired by `DoodStreamClient` / `DoodStreamSDK` composition root), passing an offline contract suite loading all 33 canonical fixtures from `spec/fixtures/`, and incorporating every cross-SDK parity rule hardened in Milestone 2.

**Tech Stack:** Java 21/25 LTS (`java.net.http.HttpClient`, Jackson 3 LTS `tools.jackson.core:jackson-databind:3.1.10`, JUnit 6 `6.1.3`, Maven), PHP 8.4–8.6 (PSR-18 + Guzzle `7.19`/`8.9`, `readonly` DTOs, PHPUnit `12.5`/`13.5`, Composer), Rust 2024 (`MSRV 1.85.0`, `reqwest 0.13`, `tokio 1`, `serde 1`, `thiserror 2`, `wiremock 0.6`), Ruby 3.4–4.1 (`Data.define`, `faraday 2`, `faraday-multipart`, `rspec 3.13`, `webmock`), Elixir 1.18–1.20 / OTP 27–29 (`req 0.7`, built-in `JSON`, `ExUnit` + `Req.Test`/`plug`).

**Spec:** `docs/superpowers/specs/2027-01-01-doodstream-sdk-design.md`

## Global Constraints

- Default `baseUrl`: `"https://doodapi.co/api"` (trailing slash stripped); default `embedBaseUrl`: `"https://dood.so"` (trailing slash stripped); default timeouts: `30s` standard API / `10m` upload; default retry policy: `maxRetries = 3`, `baseDelay = 500ms` + exponential backoff + jitter, honoring `Retry-After` (seconds with NaN/Inf/overflow guards OR HTTP-date); optional client-side 10 req/s rate-limiter hook disabled by default.
- Exact return contract: every one of the 21 HTTP service methods returns its unwrapped normalized model `T` directly (envelope metadata `msg`, `status`, `server_time` is verified on every call and surfaced on `ApiError` and `RemoteUploadActionResult`).
- Exact 21 HTTP operations across 6 services:
  - `AccountService` (3): `GET /account/info`, `GET /account/stats` (`last?`, `from_date?`, `to_date?`), `GET /dmca/list` (`per_page?`, `page?`)
  - `UploadService` (3 + high-level helper): `GET /upload/server`, `POST {uploadServerUrl}?{api_key}` (multipart `api_key`, `file`, optional `fld_id`), `GET /file/clone` (`file_code`, `fld_id?`), plus `uploadFile(...)` chaining steps 4 + 5
  - `RemoteUploadService` (5 + convenience helpers): `GET /upload/url`, `GET /urlupload/list`, `GET /urlupload/status`, `GET /urlupload/slots`, `GET /urlupload/actions` (`restartErrors`, `clearErrors`, `clearAll`, `deleteTransfer`, `performActions`)
  - `FolderService` (3): `GET /folder/create`, `GET /folder/rename`, `GET /folder/list` (`fld_id` default `"0"`, `only_folders?` bool → `0|1`)
  - `FileService` (7): `GET /file/list` (`page?`, `per_page?` `1..200`, `fld_id?`, `created?`), `GET /file/check` (single or list joined with `,`), `GET /file/info` (single or list joined with `,`), `GET /file/image` (single or list joined with `,`), `GET /file/rename`, `GET /file/move` (`fld_id` `"0"` for root), `GET /search/videos`
- Strict envelope validation (Milestone 2 parity rule): HTTP 2xx JSON responses MUST contain a valid `status == 200` (integer or numeric string). If `status` is missing/`null` on HTTP 2xx, throw `AuthenticationError` when `msg` matches `"invalid key"`, `"invalid api key"`, or `"wrong auth"` (case-insensitive), else `ApiError` with redacted snippet. Non-2xx HTTP status is overridden by envelope `status` ONLY when envelope `status` ∈ `{401, 403, 404, 429}`.
- All 7 upstream quirks + strict shape validation:
  1. String-or-int envelope `status`.
  2. Non-200 API `status` inside HTTP 200 mapped to `AuthenticationError` (`401`/`403` or auth-failure msg), `RateLimitError` (`429`), `NotFoundError` (`404`), `ApiError` (other).
  3. `account/stats`: only `null`/missing or empty `{}` → `[]` (arbitrary non-empty objects or strings throw `ApiError`).
  4. `account/info`: `premim_expire` falls back to `premium_expire` when missing OR empty `""`; `storage_left` maps to nullable `int64` + `isStorageUnlimited: bool`.
  5. String booleans `"true"`/`"false"` (case-insensitive) and JSON booleans → native `bool`.
  6. Reserved keyword `"public"` → `isPublic` / `is_public` / `public_flag` (idiomatic per language).
  7. `search/videos`: only `null`/missing, `""`, `"true"`, `"false"` (case-insensitive, trimmed), or empty `{}` → `[]` (arbitrary non-empty strings or non-empty objects throw `ApiError` with exact-key redaction).
  - Plus: list parsers (`dmca/list`, `urlupload/list`, `urlupload/status`, `file/check`, `file/info`, `file/image`) allow only array or `null`/missing → `[]` (unexpected shapes throw `ApiError`); `folder/list` omitted/`null` `files`/`folders` → `[]`; non-JSON HTML CDN `502` → `ApiError` with HTTP status + redacted truncated snippet (redacted before truncation).
- Exact scalar type rules: IDs/codes = `string` (accepting `file_code`/`filecode`, `fld_id`/`folder_id`, `protected_dl`/`protected_download`); counts/sizes/durations/slots = `int64` (parsed from int or numeric string); flags (`canplay`, `public`) = `bool`; monetary (`balance`, `profit_views`, `profit_total`) = exact decimal `string`; timezone-less timestamps = `string` (nullable when `""`); `created` filter validates `"YYYY-MM-DD HH:MM:SS"` calendar format or non-negative integer minutes ago.
- Idempotency-safe retry matrix: `429` (HTTP or API-level) retried on ALL 20 GETs and ONLY replayable `POST {uploadServerUrl}` sources (file path or stream factory, reusing the same `uploadServerUrl`, NEVER buffering non-seekable streams into RAM). Transient `5xx` retried ONLY on the 13 idempotent read GETs (`account/info`, `account/stats`, `dmca/list`, `upload/server`, `urlupload/list`, `urlupload/status`, `urlupload/slots`, `folder/list`, `file/list`, `file/check`, `file/info`, `file/image`, `search/videos`), NEVER on the 7 mutating GETs (`folder/create`, `folder/rename`, `file/rename`, `file/move`, `file/clone`, `upload/url`, `urlupload/actions`) or `POST {uploadServerUrl}`.
- Strict API-key redaction across config `toString`/`Debug`/`inspect`, query params, bare `?{api_key}` (preserving `&` delimiter), JSON `"api_key"`/`"key"` (preserving closing quote!), error snippets (redacted before truncation), and wrapped errors (NEVER attach raw unredacted underlying transport exceptions/causes).
- Multipart filename escaping escapes `\` before `"` and strips CR/LF.
- Pure zero-network `ExtrasService` (`buildRemoteSplashUrl`, `buildRemoteSubtitlesUrl`, `buildRemoteSubtitleJsonUrl`, `buildEmbedUrl`): path-escapes `code`, rejects extra segments / internal whitespace / non-`/e/` absolute URLs (e.g. `https://dood.re/d/abc123`), rewrites mirror origins to `embedBaseUrl`, throws `ValidationError` if both `subtitles` and `subtitleJsonUrl` are supplied.
- Initial version `1.0.0` across all 5 SDKs. Do NOT commit build/vendor artifacts (`target/`, `vendor/`, `.bundle/`, `_build/`, `deps/`).
- Local sandbox vs Jan 2027 CI matrix:
  - **Java:** local `openjdk 21.0.13` + Maven `3.9.15` (full `mvn test` locally; CI tests Java `21` & `25` LTS).
  - **PHP:** local `PHP 8.3.6` + Composer `2.11.2` (`"php": ">=8.3"`, `"guzzlehttp/guzzle": "^7.19 || ^8.9"`, `"phpunit/phpunit": "^12.5 || ^13.5"` so local `vendor/bin/phpunit` runs on PHP 8.3 while CI tests PHP `8.4`, `8.5`, `8.6` with Guzzle 8.9 + PHPUnit 13.5).
  - **Rust:** local `rustc 1.100.0` + `cargo 1.100.0` (full `cargo clippy --all-targets -- -D warnings && cargo test` locally; CI tests MSRV `1.85.0` + `stable`).
  - **Ruby:** local `ruby 3.2.3` + `bundle 4.1.0` (`required_ruby_version = ">= 3.2"` so `Data.define` and `bundle exec rspec` run locally while CI tests Ruby `3.4`, `4.0`, `4.1` and README recommends Ruby `>= 3.4`).
  - **Elixir:** not installed locally (Spec §8.3); full `mix test` runs in CI via `erlef/setup-beam@v1` on Elixir `1.18`/OTP `27` and Elixir `1.20`/OTP `28` & `29` (do NOT install outdated Ubuntu apt Elixir locally).

## Review Focus

1. **Cross-SDK envelope/status & shape drift** (missing `status` defaulting to `200`, HTTP `429` downgraded by body `500`, broad `[]` fallbacks on unexpected shapes). *(Pinned by negative envelope & shape tests in Tasks 1–5.)*
2. **Non-seekable streaming upload buffering or stream-handle leaks** (Java `InputStream`, PHP `resource`, Rust `reqwest::Body::wrap_stream`, Ruby `IO`, Elixir `Stream`). *(Pinned by streaming & replayable vs non-replayable `429` tests in Tasks 1–5.)*
3. **API-key leaks via native HTTP exceptions, `Debug`/`inspect`, or regex bugs** (Java `HttpClient` cause, PHP `GuzzleException`, Rust `reqwest::Error::without_url`, Ruby `Faraday::Error`, Elixir `Req.TransportError`). *(Pinned by redaction assertions across `toString`/`Debug`/`inspect`, errors, and JSON/bare-URL patterns in Tasks 1–5.)*
4. **Mutating GET endpoints retried on `5xx` or NaN/Inf/overflow `Retry-After` hangs.** *(Pinned by full 13-read / 7-mutating-GET retry matrix & `Retry-After` edge tests in Tasks 1–5.)*
5. **Broken Scalar `$ref` paths across 210 snippets (`curl` + 9 SDKs) or CI YAML syntax errors.** *(Pinned by `test_openapi.py`, `test_scalar_docs.py`, and `test_workflows.py` in Tasks 6–7.)*

---

## File Structure

- `sdks/java/` — `pom.xml`, `.gitignore`, `src/main/java/io/github/msolimanacc/doodstream/{domain,infrastructure,application}/`, `DoodStreamClient.java`, `src/test/java/.../`, `README.md`.
- `sdks/php/` — `composer.json`, `.gitignore`, `phpunit.xml.dist`, `src/{Domain,Infrastructure,Application}/`, `src/DoodStreamClient.php`, `tests/`, `README.md`.
- `sdks/rust/` — `Cargo.toml`, `.gitignore`, `src/{domain,infrastructure,application}/`, `src/client.rs`, `src/lib.rs`, `tests/`, `README.md`.
- `sdks/ruby/` — `doodstream-sdk.gemspec`, `Gemfile`, `.gitignore`, `lib/doodstream_sdk/{domain,infrastructure,application}/`, `lib/doodstream_sdk/client.rb`, `lib/doodstream_sdk.rb`, `spec/`, `README.md`.
- `sdks/elixir/` — `mix.exs`, `.gitignore`, `lib/doodstream_sdk/{domain,infrastructure,application}/`, `lib/doodstream_sdk.ex`, `test/`, `README.md`.
- `spec/snippets/{java,php,rust,ruby,elixir}/<operationId>.{java,php,rs,rb,ex}` (105 files) + updated `spec/openapi.yaml`, `spec/snippets/README.md`, `spec/tests/test_openapi.py`, `spec/tests/test_scalar_docs.py`.
- `.github/workflows/ci-sdks.yml`, `spec/tests/test_workflows.py`, and root `README.md`.

---

### Task 1: Java 21/25 LTS SDK (`sdks/java/`, `io.github.msolimanacc:doodstream-sdk`)

**Files:**
- Create: `sdks/java/pom.xml`, `sdks/java/.gitignore`, `sdks/java/README.md`
- Create: `sdks/java/src/main/java/io/github/msolimanacc/doodstream/domain/*.java` (`DoodStreamConfig`, `RetryPolicy`, `DoodStreamException` + subclasses, immutable `record` models, `HttpTransport`, `Sleeper`, `RateLimiter`)
- Create: `sdks/java/src/main/java/io/github/msolimanacc/doodstream/infrastructure/*.java` (`ApiKeyRedactor`, `DoodStreamJson`, `JdkHttpTransport`, `RetryingHttpTransport`)
- Create: `sdks/java/src/main/java/io/github/msolimanacc/doodstream/application/*.java` (`AccountService`, `UploadService`, `RemoteUploadService`, `FolderService`, `FileService`, `ExtrasService`)
- Create: `sdks/java/src/main/java/io/github/msolimanacc/doodstream/DoodStreamClient.java`
- Test: `sdks/java/src/test/java/io/github/msolimanacc/doodstream/{ContractTest,RetryAndRedactionTest,UploadStreamingTest,ExtrasAndValidationTest}.java`

**Interfaces:**
- Consumes: Canonical 33 fixtures from `../../spec/fixtures/`.
- Produces (`io.github.msolimanacc:doodstream-sdk` v`1.0.0`, Java 21 LTS release target, Jackson 3 LTS `tools.jackson.core:jackson-databind:3.1.10`, JUnit 6 `6.1.3`):
  - `DoodStreamClient` (`implements AutoCloseable`) exposing `account()`, `upload()`, `remoteUpload()`, `folders()`, `files()`, `extras()`
  - Streaming uploads via `java.net.http.HttpRequest.BodyPublishers` custom multipart publisher (no full-file RAM buffer): `uploadFile(Path filePath, String folderId)`, `uploadFile(InputStream stream, String fileName, String folderId)` (non-replayable — no `429` retry), `uploadFile(Supplier<InputStream> streamFactory, String fileName, String folderId)` (replayable on `429` reusing same `uploadServerUrl`)
  - Injectable `HttpClient` / `HttpTransport` and `Sleeper` via `DoodStreamConfig.builder(apiKey)`
  - Redacted `toString()` on `DoodStreamConfig` and all exception messages (no raw `HttpRequest`/transport `Throwable` cause leaking `?key=`)

- [ ] **Step 1: Scaffold `pom.xml`, `.gitignore`, and write failing JUnit 6 tests**
  Cover all 21 operations, all 33 canonical fixtures, missing envelope `status`, HTTP `429` + body `500` precedence, `search/videos` & `account/stats` & list unexpected-shape rejection, `premim_expire: ""` fallback, streaming non-replayable vs replayable `429` upload retry, `503` idempotency matrix, `Retry-After` NaN/Inf/overflow, API-key redaction in `toString()`/`getMessage()`/`cause`, `\`+`"` filename escaping, `created` timestamp validation, and `ExtrasService` zero-network builders.
- [ ] **Step 2: Run `mvn -f sdks/java/pom.xml test` to verify RED**
  Expected: FAIL (missing main classes).
- [ ] **Step 3: Implement `domain/`, `infrastructure/`, `application/`, `DoodStreamClient`, and `sdks/java/README.md`**
- [ ] **Step 4: Run `mvn -f sdks/java/pom.xml test` to verify GREEN**
  Expected: PASS (0 failures, 0 errors).
- [ ] **Step 5: Commit**
  ```bash
  git add sdks/java/
  git commit -m "feat(java): add Java 21/25 LTS SDK with Jackson 3 and streaming uploads"
  ```

---

### Task 2: PHP 8.4–8.6 SDK (`sdks/php/`, `msolimanacc/doodstream-sdk`)

**Files:**
- Create: `sdks/php/composer.json`, `sdks/php/phpunit.xml.dist`, `sdks/php/.gitignore`, `sdks/php/README.md`
- Create: `sdks/php/src/Domain/*.php` (`DoodStreamConfig`, `RetryPolicy`, `Exceptions`, `readonly` DTO models, `HttpTransportInterface`, `SleeperInterface`, `RateLimiterInterface`)
- Create: `sdks/php/src/Infrastructure/*.php` (`ApiKeyRedactor`, `DoodStreamJson`, `Psr18HttpTransport`, `RetryingHttpTransport`)
- Create: `sdks/php/src/Application/*.php` (`AccountService`, `UploadService`, `RemoteUploadService`, `FolderService`, `FileService`, `ExtrasService`)
- Create: `sdks/php/src/DoodStreamClient.php`
- Test: `sdks/php/tests/{ContractTest,RetryAndRedactionTest,UploadStreamingTest,ExtrasAndValidationTest}.php`

**Interfaces:**
- Consumes: Canonical 33 fixtures from `../../spec/fixtures/`.
- Produces (`msolimanacc/doodstream-sdk` v`1.0.0`, namespace `DoodStream\Sdk`, `declare(strict_types=1)`):
  - `composer.json`: `"php": ">=8.3"`, PSR-18 (`psr/http-client ^1.0`, `psr/http-factory ^1.1`, `psr/http-message ^2.0`), `"guzzlehttp/guzzle": "^7.19 || ^8.9"`, dev `"phpunit/phpunit": "^11.5 || ^12.5 || ^13.5"` (compatible with local PHP 8.3 and CI PHP 8.4–8.6)
  - `DoodStreamClient` exposing `account()`, `upload()`, `remoteUpload()`, `folders()`, `files()`, `extras()`
  - Streaming uploads via PSR-7 `StreamInterface` / `fopen` resource / `callable(): StreamInterface|resource` factory / `uploadFileFromPath(string $path, ?string $folderId = null)` (replayable on `429` reusing `uploadServerUrl`; non-seekable streams never buffered or retried)
  - Injectable PSR-18 `ClientInterface` + PSR-17 factories and `SleeperInterface`

- [ ] **Step 1: Scaffold `composer.json`, install dependencies, and write failing PHPUnit tests**
  Cover all 21 operations, all 33 canonical fixtures, envelope & shape strictness, HTTP `429` + body `500` precedence, `premim_expire: ""` fallback, streaming non-replayable vs replayable `429` upload retry, `503` idempotency matrix, `Retry-After` NaN/Inf/overflow, API-key redaction in `__debugInfo()`/`__toString()`/`getMessage()`/`getPrevious()`, `\`+`"` filename escaping, `created` timestamp validation, and `ExtrasService`.
- [ ] **Step 2: Run `composer --working-dir=sdks/php test` to verify RED**
  Expected: FAIL (missing SDK classes).
- [ ] **Step 3: Implement `Domain/`, `Infrastructure/`, `Application/`, `DoodStreamClient`, and `sdks/php/README.md`**
- [ ] **Step 4: Run `composer --working-dir=sdks/php test` to verify GREEN**
  Expected: PASS (0 failures, 0 warnings).
- [ ] **Step 5: Commit**
  ```bash
  git add sdks/php/
  git commit -m "feat(php): add PSR-18 PHP SDK with Guzzle adapter and streaming uploads"
  ```

---

### Task 3: Rust 2024 Edition SDK (`sdks/rust/`, `doodstream-sdk`)

**Files:**
- Create: `sdks/rust/Cargo.toml`, `sdks/rust/.gitignore`, `sdks/rust/README.md`
- Create: `sdks/rust/src/domain/{mod,config,errors,models,ports}.rs`
- Create: `sdks/rust/src/infrastructure/{mod,redact,parsers,http_transport,retry_transport}.rs`
- Create: `sdks/rust/src/application/{mod,account,upload,remote_upload,folders,files,extras}_service.rs`
- Create: `sdks/rust/src/{client,lib}.rs`
- Test: `sdks/rust/tests/{contract,retry_redaction,upload_streaming,extras_validation}.rs`

**Interfaces:**
- Consumes: Canonical 33 fixtures from `../../spec/fixtures/`.
- Produces (`doodstream-sdk` v`1.0.0`, `edition = "2024"`, `rust-version = "1.85"`):
  - `reqwest = "0.13"`, `tokio = { version = "1", features = ["fs", "rt", "time", "io-util"] }`, `serde = { version = "1", features = ["derive"] }`, `serde_json = "1"`, `thiserror = "2"`, `futures-util = "0.3"`, `url = "2"`, dev `wiremock = "0.6"`, `tokio = { features = ["macros", "rt-multi-thread"] }`
  - `DoodStreamClient::new(api_key)` / `DoodStreamClient::from_config(config)` exposing `.account()`, `.upload()`, `.remote_upload()`, `.folders()`, `.files()`, `.extras()`
  - Custom redacted `fmt::Debug` for `DoodStreamConfig` and `DoodStreamClient`
  - Strip URLs on `reqwest::Error` via `.without_url()` + exact-key/pattern redaction before returning `DoodStreamError::Network`
  - Streaming multipart uploads via `reqwest::Body::wrap_stream` (`upload_file_from_path`, non-replayable stream upload, replayable factory upload reusing `uploadServerUrl`)

- [ ] **Step 1: Scaffold `Cargo.toml`, `.gitignore`, and write failing `wiremock` integration tests**
  Cover all 21 operations, all 33 canonical fixtures, envelope & shape strictness, HTTP `429` + body `500` precedence, `premim_expire: ""` fallback, streaming non-replayable vs replayable `429` upload retry, `503` idempotency matrix, `Retry-After` NaN/Inf/overflow, `Debug`/`Display` API-key redaction (including `reqwest::Error::without_url`), `\`+`"` filename escaping, `created` timestamp validation, and `ExtrasService`.
- [ ] **Step 2: Run `cargo test --manifest-path sdks/rust/Cargo.toml` to verify RED**
  Expected: FAIL (missing modules/types).
- [ ] **Step 3: Implement `domain/`, `infrastructure/`, `application/`, `client.rs`, `lib.rs`, and `sdks/rust/README.md`**
- [ ] **Step 4: Run `cargo clippy --manifest-path sdks/rust/Cargo.toml --all-targets -- -D warnings && cargo test --manifest-path sdks/rust/Cargo.toml` to verify GREEN**
  Expected: PASS (0 warnings, 0 failures).
- [ ] **Step 5: Commit**
  ```bash
  git add sdks/rust/
  git commit -m "feat(rust): add Rust 2024 doodstream-sdk with reqwest streaming uploads"
  ```

---

### Task 4: Ruby 3.4–4.1 SDK (`sdks/ruby/`, `doodstream-sdk`)

**Files:**
- Create: `sdks/ruby/doodstream-sdk.gemspec`, `sdks/ruby/Gemfile`, `sdks/ruby/.gitignore`, `sdks/ruby/README.md`
- Create: `sdks/ruby/lib/doodstream_sdk/domain/{config,errors,models,ports}.rb`
- Create: `sdks/ruby/lib/doodstream_sdk/infrastructure/{redact,parsers,http_transport,retry_transport}.rb`
- Create: `sdks/ruby/lib/doodstream_sdk/application/{account,upload,remote_upload,folders,files,extras}_service.rb`
- Create: `sdks/ruby/lib/doodstream_sdk/{client,version}.rb`, `sdks/ruby/lib/doodstream_sdk.rb`
- Test: `sdks/ruby/spec/{spec_helper,contract_spec,retry_redaction_spec,upload_streaming_spec,extras_validation_spec}.rb`

**Interfaces:**
- Consumes: Canonical 33 fixtures from `../../spec/fixtures/`.
- Produces (`doodstream-sdk` v`1.0.0`, module `DoodStreamSDK`):
  - `required_ruby_version = ">= 3.2"` (local VM runs Ruby 3.2.3; README and CI target Ruby 3.4 / 4.0 / 4.1)
  - Runtime deps: `faraday ~> 2.10`, `faraday-multipart ~> 1.0`; dev deps: `rspec ~> 3.13`, `webmock`
  - Immutable `Data.define` models; `DoodStreamSDK::Client` exposing `#account`, `#upload`, `#remote_upload`, `#folders`, `#files`, `#extras`
  - Streaming uploads via `Faraday::Multipart::FilePart` (`upload_file_from_path`, `upload_file` with `IO` [non-replayable], `upload_file_replayable` with `-> { File.open(...) }` factory)
  - Redacted `#inspect` / `#to_s` on `Config` and `Client`; never chain raw `Faraday::Error` containing `?key=`

- [ ] **Step 1: Scaffold gemspec/Gemfile, install bundle (locally into ignored `.bundle/`/`vendor/bundle`), and write failing RSpec specs**
  Cover all 21 operations, all 33 canonical fixtures, envelope & shape strictness, HTTP `429` + body `500` precedence, `premim_expire: ""` fallback, streaming non-replayable vs replayable `429` upload retry, `503` idempotency matrix, `Retry-After` NaN/Inf/overflow, `inspect`/`to_s`/error redaction, `\`+`"` filename escaping, `created` timestamp validation, and `ExtrasService`.
- [ ] **Step 2: Run `BUNDLE_GEMFILE=sdks/ruby/Gemfile bundle exec rspec sdks/ruby/spec` to verify RED**
  Expected: FAIL (missing library files).
- [ ] **Step 3: Implement `domain/`, `infrastructure/`, `application/`, `client.rb`, `doodstream_sdk.rb`, and `sdks/ruby/README.md`**
- [ ] **Step 4: Run `BUNDLE_GEMFILE=sdks/ruby/Gemfile bundle exec rspec sdks/ruby/spec` to verify GREEN**
  Expected: PASS (0 failures).
- [ ] **Step 5: Commit**
  ```bash
  git add sdks/ruby/
  git commit -m "feat(ruby): add Ruby doodstream-sdk with Data.define models and Faraday streaming"
  ```

---

### Task 5: Elixir 1.18–1.20 / OTP 27–29 SDK (`sdks/elixir/`, `doodstream_sdk`)

**Files:**
- Create: `sdks/elixir/mix.exs`, `sdks/elixir/.formatter.exs`, `sdks/elixir/.gitignore`, `sdks/elixir/README.md`
- Create: `sdks/elixir/lib/doodstream_sdk/domain/{config,error,models,http_transport}.ex`
- Create: `sdks/elixir/lib/doodstream_sdk/infrastructure/{redact,parsers,req_transport,retry_transport}.ex`
- Create: `sdks/elixir/lib/doodstream_sdk/application/{account,upload,remote_upload,folders,files,extras}.ex`
- Create: `sdks/elixir/lib/doodstream_sdk.ex`
- Test: `sdks/elixir/test/{test_helper,contract_test,retry_redaction_test,upload_streaming_test,extras_validation_test}.exs`

**Interfaces:**
- Consumes: Canonical 33 fixtures from `../../spec/fixtures/`.
- Produces (`doodstream_sdk` v`1.0.0`, Elixir `~> 1.18`, OTP `27`–`29`, built-in `JSON` module, `req ~> 0.7`, test `plug ~> 1.16` for `Req.Test`):
  - `DoodStreamSDK.new(api_key, opts \\ [])` returning immutable `%DoodStreamSDK.Client{}` struct
  - Context modules: `DoodStreamSDK.Account`, `DoodStreamSDK.Upload`, `DoodStreamSDK.RemoteUpload`, `DoodStreamSDK.Folders`, `DoodStreamSDK.Files`, `DoodStreamSDK.Extras`
  - Idiomatic `{:ok, result} | {:error, %DoodStreamSDK.Error{}}` return tuples with `type: :validation | :authentication | :rate_limit | :not_found | :api | :network`
  - Redacted `Inspect` protocol impl on `DoodStreamSDK.Domain.Config` and `DoodStreamSDK.Client`
  - Streaming uploads via `File.stream!` / `Enumerable` / replayable 0-arity factory function (`upload_file_from_path`, `upload_file`, `upload_file_replayable`)
  - *Toolchain note:* Elixir is NOT installed in this VM (Spec §8.3). Perform thorough static syntax/parity audit during implementation & review; live `mix test` runs in GitHub Actions (`ci-sdks.yml` Task 7).

- [ ] **Step 1: Scaffold `mix.exs`, `.formatter.exs`, `.gitignore`, and write comprehensive `ExUnit` + `Req.Test` tests**
  Cover all 21 operations, all 33 canonical fixtures, envelope & shape strictness, HTTP `429` + body `500` precedence, `premim_expire: ""` fallback, streaming non-replayable vs replayable `429` upload retry, `503` idempotency matrix, `Retry-After` NaN/Inf/overflow, `Inspect`/error redaction, `\`+`"` filename escaping, `created` timestamp validation, and `Extras`.
- [ ] **Step 2: Implement `domain/`, `infrastructure/`, `application/`, `lib/doodstream_sdk.ex`, and `sdks/elixir/README.md`**
- [ ] **Step 3: Perform careful static syntax/contract verification (balanced `do`/`end`, aliases, module names, exact `spec/fixtures/` paths, zero secrets)**
  Verify all 33 fixture filenames referenced in `test/` exist under `spec/fixtures/` and zero mismatched module/function calls exist using a Python check script.
- [ ] **Step 4: Commit**
  ```bash
  git add sdks/elixir/
  git commit -m "feat(elixir): add Elixir 1.18-1.20 doodstream_sdk with Req and built-in JSON"
  ```

---

### Task 6: Extended Backend Scalar Snippets (`spec/snippets/{java,php,rust,ruby,elixir}/`, 105 files) & OpenAPI Wiring

**Files:**
- Create: `spec/snippets/java/<operationId>.java` (21 files)
- Create: `spec/snippets/php/<operationId>.php` (21 files)
- Create: `spec/snippets/rust/<operationId>.rs` (21 files)
- Create: `spec/snippets/ruby/<operationId>.rb` (21 files)
- Create: `spec/snippets/elixir/<operationId>.ex` (21 files)
- Modify: `spec/openapi.yaml` (append `java`, `php`, `rust`, `ruby`, `elixir` `x-codeSamples` `$ref`s to all 21 operations → 210 total external `$ref`s)
- Modify: `spec/snippets/README.md`
- Modify: `spec/tests/test_openapi.py`
- Modify: `spec/tests/test_scalar_docs.py`

**Interfaces:**
- Consumes: Exact public APIs implemented in Tasks 1–5.
- Produces: 105 real idiomatic snippet files reading `DOODSTREAM_API_KEY` from env var with zero hardcoded secrets, wired into `spec/openapi.yaml` (210 total `$ref`s: 10 languages × 21 ops).

- [ ] **Step 1: Extend `spec/tests/test_openapi.py` and `spec/tests/test_scalar_docs.py` to require all 10 languages (`shell`, `csharp`, `typescript`, `python`, `go`, `java`, `php`, `rust`, `ruby`, `elixir`) = 210 `$ref` snippets**
- [ ] **Step 2: Run `python3 -m unittest spec/tests/test_openapi.py spec/tests/test_scalar_docs.py -v` to verify RED**
- [ ] **Step 3: Author all 105 snippet files matching exact Tasks 1–5 APIs, wire `$ref`s in `spec/openapi.yaml`, and update `spec/snippets/README.md`**
- [ ] **Step 4: Syntax-check snippets locally where runtimes exist (`php -l`, `ruby -c`, Ruby Psych duplicate-key check) and run `python3 -m unittest spec/tests/test_openapi.py spec/tests/test_scalar_docs.py -v` to verify GREEN**
- [ ] **Step 5: Commit**
  ```bash
  git add spec/snippets/ spec/openapi.yaml spec/tests/test_openapi.py spec/tests/test_scalar_docs.py
  git commit -m "feat(spec): add 105 extended backend SDK snippets and wire into OpenAPI 3.1"
  ```

---

### Task 7: Extended Backend CI Matrix & Root Hub README

**Files:**
- Modify: `.github/workflows/ci-sdks.yml` (add Java `21`/`25`, PHP `8.4`/`8.5`/`8.6`, Rust `1.85.0`/`stable`, Ruby `3.4`/`4.0`/`4.1`, Elixir `1.18`+OTP `27` & `1.20`+OTP `28`/`29` jobs)
- Modify: `spec/tests/test_workflows.py` (assert all 9 backend SDK CI matrices)
- Modify: `README.md` (mark Milestone 3 Complete, add live relative links to `sdks/{java,php,rust,ruby,elixir}/`, update snippet count to `189 SDK snippets / 210 total with cURL`, preserve trailing newline)

- [ ] **Step 1: Extend `spec/tests/test_workflows.py` with failing assertions for Java, PHP, Rust, Ruby, and Elixir matrices**
- [ ] **Step 2: Run `python3 -m unittest spec/tests/test_workflows.py -v` to verify RED**
- [ ] **Step 3: Update `.github/workflows/ci-sdks.yml` (renaming workflow to `SDK CI`) and `README.md`**
- [ ] **Step 4: Run `python3 -m unittest discover -s spec/tests -v` to verify GREEN**
- [ ] **Step 5: Commit**
  ```bash
  git add .github/workflows/ci-sdks.yml spec/tests/test_workflows.py README.md
  git commit -m "ci(sdks): add extended backend LTS matrix and update hub README"
  ```

---

## Self-Review Summary

- **Spec coverage:** Implements all 5 Milestone 3 SDKs (Spec §6.1 & §8.2), wires 105 new Scalar snippets (210 total), extends `.github/workflows/ci-sdks.yml` for all 9 backend SDKs on verified Jan 2027 LTS/stable versions, and updates root `README.md`.
- **Cross-SDK parity:** Carries forward every Milestone 2 fix-wave hardening (`status == 200` requirement, non-2xx override allowlist `{401, 403, 404, 429}`, strict shape validation, `premim_expire: ""` fallback, `\`-before-`"` filename escaping, `bareKeyPattern` `&` delimiter, `Retry-After` finiteness/overflow guard, no raw transport cause leaks).
- **Review Focus coverage:** All 5 failure modes are explicitly pinned by test expectations in Tasks 1–7.
- **Proportion:** Concise task contracts, interfaces, exact commands, and local-vs-CI toolchain matrix — zero pasted implementation transcripts.
