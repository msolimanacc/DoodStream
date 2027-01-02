# ![DoodStream](https://user-images.githubusercontent.com/99098261/199379369-158b9439-0b5b-4521-ae7c-5103a8815892.png)

# DoodStream Multi-Language SDK Monorepo

Unified, Clean Architecture DoodStream SDK monorepo backed by a canonical OpenAPI 3.1.0 specification, shared contract test fixtures, static Scalar API documentation, and long-tail codegen configurations.

- **Interactive API Reference (Scalar UI):** [`docs/api/index.html`](docs/api/index.html) ([hosting & self-hosted proxy guide](docs/api/README.md))
- **Canonical OpenAPI 3.1.0 Spec:** [`spec/openapi.yaml`](spec/openapi.yaml)
- **Shared Contract Fixtures:** [`spec/fixtures/manifest.json`](spec/fixtures/manifest.json)
- **Long-Tail Codegen (OpenAPI Generator & Kiota):** [`spec/codegen/README.md`](spec/codegen/README.md)
- **Architecture & Design Specification:** [`docs/superpowers/specs/2027-01-01-doodstream-sdk-design.md`](docs/superpowers/specs/2027-01-01-doodstream-sdk-design.md)

---

## Milestone Status

| Milestone | Scope | Status |
|---|---|---|
| **Milestone 1** | OpenAPI 3.1.0 spec (`spec/openapi.yaml`), 33 shared contract fixtures (32 JSON + 1 HTML error sample) (`spec/fixtures/`), starter cURL snippets (`spec/snippets/`), long-tail codegen (`spec/codegen/`), Scalar UI (`docs/api/`), CI workflows, and root hub `README.md` | **Complete** |
| **Milestone 2** | Tier-1 Backend SDKs ([`sdks/csharp/`](sdks/csharp/), [`sdks/typescript/`](sdks/typescript/), [`sdks/python/`](sdks/python/), [`sdks/go/`](sdks/go/)), 84 SDK OpenAPI snippets, LTS CI matrix (`.github/workflows/ci-sdks.yml`), and legacy root v1 C# removal (preserved in git history) | **Complete** |
| **Milestone 3** | Extended Backend SDKs ([`sdks/java/`](sdks/java/), [`sdks/php/`](sdks/php/), [`sdks/rust/`](sdks/rust/), [`sdks/ruby/`](sdks/ruby/), [`sdks/elixir/`](sdks/elixir/)), 189 SDK snippets / 210 total with cURL, and extended LTS CI matrix (`.github/workflows/ci-sdks.yml`) | **Complete** |
| **Milestone 4** | Native Mobile & Cross-Platform SDKs ([`sdks/kotlin/`](sdks/kotlin/), [`sdks/swift/`](sdks/swift/), [`sdks/dart/`](sdks/dart/)), 252 SDK snippets / 273 total with cURL, and native mobile CI matrix (`ubuntu-latest` + `macos-latest` in `.github/workflows/ci-sdks.yml`) | **Complete** |

---

## SDK Support Matrix (12 First-Class SDKs)

All targets are pinned to verified **January 2027 LTS / latest stable** runtimes and dependencies. All 12 first-class SDKs (9 backend + 3 native mobile / cross-platform, plus React Native / Expo via TypeScript) are live under `sdks/` (Milestones 1–4 **Complete**).

### Backend SDKs (9)

| Language & Path | Package Coordinate | Target Runtime (Jan 2027 LTS / Stable) | Core Stack | Milestone |
|---|---|---|---|---|
| **TypeScript / Node.js**<br>[`sdks/typescript/`](sdks/typescript/) | `@msolimanacc/doodstream-sdk` | `Node >=24` → **Node 26 Active LTS (`26.15.1`)**, TS **`7.1.2`** | Native `fetch` (`undici 8.14.1`), `vitest 5.1.2` | Milestone 2 *(Complete)* |
| **C# / .NET**<br>[`sdks/csharp/`](sdks/csharp/) | `DoodStream.Sdk` (NuGet) | **`net10.0` LTS** (`10.0.16`, C# 14); **`net11.0` STS** (`11.0.1`, C# 15) | `Microsoft.Extensions.Http 10.0.16`, `System.Text.Json`, `xunit.v3 4.0.4` | Milestone 2 *(Complete)* |
| **Python**<br>[`sdks/python/`](sdks/python/) | `doodstream-sdk` (PyPI) | `>=3.12` → **Python 3.14 (`3.14.11`) / 3.15 (`3.15.3`)** | `httpx 0.29.0`, `pydantic 2.14.4`, `pytest 9.2.0` | Milestone 2 *(Complete)* |
| **Go**<br>[`sdks/go/`](sdks/go/) | `github.com/msolimanacc/DoodStream/sdks/go` | **`go 1.26`** → **Go `1.27.5`** (`v1.0.0`) | Stdlib `net/http`, `encoding/json`, `io.Pipe` + `mime/multipart` | Milestone 2 *(Complete)* |
| **Java**<br>[`sdks/java/`](sdks/java/) | `io.github.msolimanacc:doodstream-sdk` | **Java 21 LTS** → **Java 25 LTS (`25.0.5.1`)** | `java.net.http.HttpClient`, Jackson 3 LTS (`3.1.10`), JUnit 6 (`6.1.3`) | Milestone 3 *(Complete)* |
| **PHP**<br>[`sdks/php/`](sdks/php/) | `msolimanacc/doodstream-sdk` (Packagist) | `>=8.4` → **PHP 8.5 (`8.5.14`) / 8.6 (`8.6.1`)** | PSR-18 + `guzzlehttp/guzzle 8.9.1`, `phpunit/phpunit 13.5.7` | Milestone 3 *(Complete)* |
| **Rust**<br>[`sdks/rust/`](sdks/rust/) | `doodstream-sdk` (crates.io) | MSRV **`1.85.0` (`edition = "2024"`)** → **`1.101.0`** | `reqwest 0.13.6`, `tokio 1.53.5` LTS, `serde 1.0.230`, `wiremock 0.6.5` | Milestone 3 *(Complete)* |
| **Ruby**<br>[`sdks/ruby/`](sdks/ruby/) | `doodstream-sdk` (RubyGems) | `>=3.4` → **Ruby 4.0 (`4.0.10`) / 4.1 (`4.1.0`)** | `faraday 2.17.0` + `faraday-multipart`, `rspec 3.13.2` + `webmock 6.0.0` | Milestone 3 *(Complete)* |
| **Elixir**<br>[`sdks/elixir/`](sdks/elixir/) | `doodstream_sdk` (Hex) | `~> 1.18` + OTP `27` → **Elixir `1.20.5` + OTP `28 / 29`** | `req 0.7.5`, built-in `JSON`, `ExUnit` + `Req.Test` (`plug 1.21.0`) | Milestone 3 *(Complete)* |

### Native Mobile & Cross-Platform SDKs (3 + React Native / Expo)

| Platform & Path | Package Coordinate | Target Runtime (Jan 2027 Stable) | Core Stack | Milestone |
|---|---|---|---|---|
| **Kotlin (Full KMP)**<br>[`sdks/kotlin/`](sdks/kotlin/) | `io.github.msolimanacc:doodstream-sdk-kotlin` | **Kotlin `2.5.0`**, Gradle `9.8.1`, AGP `9.5.3` (`minSdk 24`, `compileSdk 37`); targets: `android`, `jvm`, `iosArm64`, `iosSimulatorArm64`, `macosArm64` | Ktor Client `3.6.3` (OkHttp & Darwin), `kotlinx.serialization 1.13.0`, `kotlinx.coroutines 1.11.0`, `kotlinx.io 0.9.3` | Milestone 4 *(Complete)* |
| **Swift (Apple & Linux)**<br>[`sdks/swift/`](sdks/swift/) | `DoodStreamSDK` (SwiftPM) | **Swift `6.4.4`** (`swift-tools-version: 6.0`, strict `Sendable`) | `Foundation` / `FoundationNetworking`, `URLSession`, `Codable`, Swift Testing | Milestone 4 *(Complete)* |
| **Dart / Flutter**<br>[`sdks/dart/`](sdks/dart/) | `doodstream_sdk` (pub.dev) | Pure Dart (`^3.8.0`), verified on **Dart `3.14.0` / Flutter `3.50.0`** | `http ^1.7.0`, `test ^1.26.0`, `lints ^6.0.0` | Milestone 4 *(Complete)* |
| **React Native / Expo** | *(Covered by `@msolimanacc/doodstream-sdk`)* | **React Native `0.89.1` / Expo SDK `58` (`58.1.5`)** | Zero-`node:*` WinterCG core `"."` (`fetch`, `FormData`, `AbortController`) | Milestone 2 *(Complete)* |

> **React Native & Expo Note:** `@msolimanacc/doodstream-sdk` keeps its main `"."` export free of `node:*` imports so React Native `0.89.1`, Expo SDK `58`, and browsers work without a separate native module (accepting `Blob | File | Uint8Array | ReadableStream<Uint8Array>` or prebuilt `FormData`). Node filesystem streaming (`uploadFileFromPath`) is isolated to the `"./node"` subpath.

---

## Clean Architecture Blueprint

Every SDK follows the same three-layer dependency rule wired by a single composition root:

```text
Application (Services)  ──▶  Domain  ◀──  Infrastructure (Transport)
          ▲                                         ▲
          └────────── DoodStreamClient ─────────────┘
                    (Composition Root)
```

- **Domain:** Pure configuration (`DoodStreamConfig` with configurable `baseUrl` defaulting to `https://doodapi.co/api` and `embedBaseUrl` defaulting to `https://dood.so`), immutable unwrapped models `T`, `HttpTransport` port, and typed error hierarchy (`DoodStreamError` → `ValidationError`, `AuthenticationError`, `RateLimitError`, `NotFoundError`, `ApiError`, `NetworkError`).
- **Application (Services):** Six focused services exposed on `DoodStreamClient` — `.account`, `.upload`, `.remoteUpload`, `.folders`, `.files`, and `.extras` — enforcing pre-flight `ValidationError` checks before network I/O.
- **Infrastructure (Transport):** Native LTS HTTP client adapter, strict URL query encoding, streaming multipart uploads (no full-file RAM buffering), idempotency-safe `429` / `5xx` exponential backoff + jitter retry policy, API key redaction in errors/logs, and all upstream wire quirk normalizations (`premim_expire`, `storage_left: "unlimited"`, `account/stats` `{}` → `[]`, string `"429"` / `"true"` coercions, `"public"` keyword mapping, polymorphic `search/videos` payloads, and non-JSON upload CDN HTML errors).

---

## Complete API Coverage (21 HTTP Operations + 4 Extras Helpers)

| Service | Operations / Methods | Endpoints / Behavior |
|---|---|---|
| **Account (3)** | `getInfo`, `getStats`, `getDmcaList` | `GET /account/info`, `GET /account/stats`, `GET /dmca/list` |
| **Upload (3 + orchestrator)** | `getUploadServer`, `uploadToServer`, `cloneFile`, `uploadFile` | `GET /upload/server`, `POST {uploadServerUrl}?{api_key}`, `GET /file/clone` |
| **Remote Upload (5 + conveniences)** | `addLink`, `list`, `getStatus`, `getSlots`, `performActions` (`restartErrors`, `clearErrors`, `clearAll`, `deleteTransfer`) | `GET /upload/url`, `GET /urlupload/list`, `GET /urlupload/status`, `GET /urlupload/slots`, `GET /urlupload/actions` |
| **Folders (3)** | `create`, `rename`, `list` | `GET /folder/create`, `GET /folder/rename`, `GET /folder/list` |
| **Files (7)** | `list`, `checkStatus`, `getInfo`, `getImages`, `rename`, `move`, `search` | `GET /file/list`, `GET /file/check`, `GET /file/info`, `GET /file/image`, `GET /file/rename`, `GET /file/move`, `GET /search/videos` |
| **Extras (3 builders + helper)** | `buildRemoteSplashUrl`, `buildRemoteSubtitlesUrl`, `buildRemoteSubtitleJsonUrl`, `buildEmbedUrl` | Zero-network URL builders rewriting any code, `/e/{code}`, or mirror URL to `embedBaseUrl` |

---

## Verification & Tooling

Run the specification, fixture, codegen, Scalar docs, workflow, and README contract suite from the repository root:

```bash
python3 -m unittest discover -s spec/tests -v
```

### Long-Tail Languages

Need a client in an unlisted language (C++, Scala, OCaml, Perl, Haskell, etc.)? See [`spec/codegen/README.md`](spec/codegen/README.md) for OpenAPI Generator and Microsoft Kiota configurations built from [`spec/openapi.yaml`](spec/openapi.yaml).
