# Long-Tail Codegen Guide (`spec/codegen`)

First-class DoodStream SDKs are maintained in the repository for primary ecosystems, while developers targeting unlisted languages (such as C++, Scala, OCaml, Perl, Dart, Haskell, PowerShell, or custom .NET/Go/Java shapes) can generate clients directly from the canonical [`../openapi.yaml`](../openapi.yaml) specification using **OpenAPI Generator** or **Microsoft Kiota**.

## Configuration Files

- [`openapitools.json`](openapitools.json) — Pins OpenAPI Generator CLI (`7.12.0`) and registers the `doodstream` generator profile pointing to `../openapi.yaml`.
- [`kiota-config.json`](kiota-config.json) — Configures Microsoft Kiota against `../openapi.yaml` with `clientClassName: "DoodStreamApiClient"` and `clientNamespaceName: "DoodStream.Generated"`.
- [`generate.sh`](generate.sh) — Convenience wrapper that validates arguments and tool availability before invoking either OpenAPI Generator or Kiota.

## Quick Start

### Using `generate.sh`

```bash
# OpenAPI Generator (any supported generator name)
./spec/codegen/generate.sh cpp-restsdk ./out/cpp
./spec/codegen/generate.sh scala-akka ./out/scala
./spec/codegen/generate.sh ocaml ./out/ocaml
./spec/codegen/generate.sh perl ./out/perl

# Microsoft Kiota (prefix language with kiota:)
./spec/codegen/generate.sh kiota:CSharp ./out/kiota-csharp
./spec/codegen/generate.sh kiota:Go ./out/kiota-go
```

### Direct CLI Invocation

```bash
# OpenAPI Generator CLI (reads spec/codegen/openapitools.json when run from spec/codegen)
(cd spec/codegen && npx @openapitools/openapi-generator-cli generate -i ../openapi.yaml -g perl -o ./out/perl)

# Microsoft Kiota
kiota generate -d spec/openapi.yaml -l CSharp -c DoodStreamApiClient -n DoodStream.Generated -o ./out/kiota-csharp
```

---

## Required Post-Generation Warnings & Caveats

Code generators emit faithful wire clients from `spec/openapi.yaml`, but DoodStream's upstream API has several runtime behaviors that generated clients do **not** handle automatically. Review these four areas before shipping a generated client.

### 1. Two-Step Dynamic-Host Upload `POST`

Standard DoodStream endpoints are `GET` requests sent to `https://doodapi.co/api?key={api_key}`. Local file uploads (`uploadLocalFile`) work differently:

1. Call `GET /upload/server` (`getUploadServer`) to obtain a dynamic CDN upload URL (for example, `https://u123.dood.to/upload/01`).
2. Issue a `POST` `multipart/form-data` request to **that returned upload server URL** (not `https://doodapi.co/api`), passing:
   - the API key as a **bare query string** (`?{api_key}`, with no `key=` name), **and**
   - multipart form fields `api_key` and `file` (plus optional `fld_id`).

Generated clients typically bind every operation to the top-level server (`https://doodapi.co/api`) and may strip or misformat bare query strings. Override the per-request base URL with the result of `/upload/server`, and handle non-JSON HTML error pages (such as Cloudflare `502` responses) from upload CDN nodes.

### 2. Upstream Quirk Normalizations

DoodStream responses exhibit live wire quirks that strict deserializers in generated clients can reject unless normalized:

- **String-or-integer `status` and HTTP `200` errors:** Successful envelopes return `"status": 200`, while rate-limit or error payloads can return `"status": "429"` (string) or integer `403`/`404` **inside an HTTP `200` response**. Always inspect the JSON `status` field after parsing, not just the HTTP status code.
- **`premim_expire` typo:** `/account/info` returns the misspelled key `premim_expire` (normalize with a fallback to `premium_expire`).
- **`storage_left: "unlimited"`:** `/account/info` may return `storage_left` as an integer byte count, a numeric string, or the literal string `"unlimited"`.
- **`account/stats` empty object `{}`:** When insufficient data exists, `GET /account/stats` returns `"result": {}` with `"msg": "Not enough reports data"` instead of an empty array `[]`. Map an empty JSON object `{}` on this endpoint to an empty list.
- **String booleans and numeric flags:** Endpoints such as `/file/rename` and `/file/move` may return `"result": "true"` (string) instead of boolean `true`, while `canplay` and `public` may arrive as `1`/`0`, `"1"`/`"0"`, or booleans.
- **`search/videos` polymorphic `result`:** Live responses return an array of file items, while legacy documentation examples show `"result": "true"`, and empty/error states can return `{}`, `""`, or `null`. Normalize non-array values to `[]`.
- **`public` reserved keyword:** File list items contain the JSON field `"public"`, which collides with reserved keywords in many target languages (e.g., C#, Java, C++, PHP). Verify the generator's renamed property (for example, `_public` or `isPublic`) and map it cleanly.
- **Additional key/nullability quirks:** `folder/list` with `only_folders=1` may omit `files` or set it to `null`; IDs and download URLs also vary across endpoints (`file_code` vs `filecode`, `fld_id` vs `folder_id`, `protected_dl` vs `protected_download`).

### 3. `429` Rate-Limit Retry & Backoff

DoodStream enforces a **`10 requests/second`** rate limit and returns `{"msg":"Too Many Requests","status":"429"}` (often with HTTP status `200` and string `"429"`, or HTTP `429`). Standard generator retry middleware only inspects HTTP status codes. Wrap generated calls with:

- Detection of both HTTP `429` and envelope `status == 429` / `"429"`.
- Bounded exponential backoff with jitter (respecting `Retry-After` if present) and client-side pacing if issuing bulk requests.

### 4. Client-Side Embed Extras URL Builders

`spec/openapi.yaml` models the 21 HTTP API endpoints. It does **not** generate DoodStream's zero-network **Embed Extras** URL builders (`buildRemoteSplashUrl`, `buildRemoteSubtitlesUrl`, `buildRemoteSubtitleJsonUrl`, and `buildEmbedUrl`).

If your application builds customized player embed links, implement those URL builders locally on top of your generated client:

- Extract the file code from a bare code (`"xxx"`), relative path (`"/e/xxx"`), or mirror URL (`"https://dood.re/e/xxx"`).
- Rewrite the origin to your configured `embedBaseUrl` (default `https://dood.so`).
- Append `c_poster`, indexed `c1_file`/`c1_label` pairs, or `subtitle_json` (mutually exclusive with `c{n}_file`/`c{n}_label`), URL-encoding all query values without performing any HTTP request.
