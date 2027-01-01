# @msolimanacc/doodstream-sdk

Clean-architecture TypeScript SDK for the DoodStream API with **zero runtime dependencies** and full support for **Node.js 24/26+ LTS**, **React Native 0.89 / Expo SDK 58**, and modern **Web/WinterCG** runtimes.

- Main entry point `"."` contains **zero `node:*` imports**, zero `require("fs")`, and zero `Buffer` references.
- Node.js filesystem streaming upload lives in `"@msolimanacc/doodstream-sdk/node"`.

## Install

```bash
npm install @msolimanacc/doodstream-sdk
```

## Quick Start

```ts
import { DoodStreamClient } from "@msolimanacc/doodstream-sdk";

const client = new DoodStreamClient({
  apiKey: process.env.DOODSTREAM_API_KEY!,
});

const account = await client.account.getInfo();
console.log(account.email, account.storageUsed, account.isStorageUnlimited);

const page = await client.files.list({ page: 1, perPage: 50, created: 60 });
console.log(page.files);
```

## Streaming File Uploads

### Node.js (`./node` subpath)

Streams directly from disk via `createReadStream` + `Readable.toWeb` without buffering into RAM, and replays automatically if DoodStream responds with `429` (reusing the same dynamic `uploadServerUrl`):

```ts
import { DoodStreamClient } from "@msolimanacc/doodstream-sdk";
import { uploadFileFromPath } from "@msolimanacc/doodstream-sdk/node";

const client = new DoodStreamClient({ apiKey: process.env.DOODSTREAM_API_KEY! });
const uploaded = await uploadFileFromPath(client, "./video.mp4", {
  folderId: "0",
  contentType: "video/mp4",
});
console.log(uploaded[0]?.fileCode);
```

### React Native / Expo & Browsers (`"."` subpath)

Pass a `Blob`, `File`, `Uint8Array`, `ReadableStream<Uint8Array>`, replayable `{ filename, getStream }`, or a prebuilt `FormData` passthrough (for bare RN `{ uri, name, type }` descriptors — the SDK never sets `Content-Type` manually when sending `FormData`):

```ts
const formData = new FormData();
formData.append("file", {
  uri: "file:///path/to/video.mp4",
  name: "video.mp4",
  type: "video/mp4",
} as unknown as Blob);

const uploaded = await client.upload.uploadFile(formData, { folderId: "0" });
```

## Zero-Network Embed Extras

All `client.extras` helpers extract the file code from bare codes (`"abc123"`), relative paths (`"/e/abc123"`), or any mirror embed URL (`"https://dood.re/e/abc123"`) and rewrite the origin to `embedBaseUrl` (default `"https://dood.so"`):

```ts
const embedUrl = client.extras.buildEmbedUrl("https://dood.re/e/abc123", {
  posterUrl: "https://cdn.example.com/poster.jpg",
  subtitles: [{ fileUrl: "https://cdn.example.com/en.vtt", label: "English" }],
});
```

Passing both `subtitles` and `subtitleJsonUrl` throws `ValidationError`.

## Configuration Defaults

| Option | Default | Notes |
| --- | --- | --- |
| `baseUrl` | `"https://doodapi.co/api"` | Trailing slash stripped |
| `embedBaseUrl` | `"https://dood.so"` | Trailing slash stripped |
| `timeoutMs` | `30_000` | Standard API calls (`AbortController`) |
| `uploadTimeoutMs` | `600_000` | Multipart video uploads |
| `retryPolicy` | `{ maxRetries: 3, baseDelayMs: 500, maxDelayMs: 30_000, jitterFactor: 0.25 }` | Honors `Retry-After` (seconds or HTTP-date) |
| `rateLimiter` | `undefined` | Optional `{ acquire(signal?): Promise<void> }` hook |

## Retry & Security Guarantees

- **HTTP/API `429`:** Retried on all endpoints (reusing the same `uploadServerUrl` for replayable upload sources only; non-seekable `ReadableStream` and prebuilt `FormData` are never buffered or retried).
- **Transient `5xx`:** Retried **only** on the 13 idempotent read endpoints — never on mutating GETs (`folder/create`, `folder/rename`, `file/rename`, `file/move`, `file/clone`, `upload/url`, `urlupload/actions`) or `POST {uploadServerUrl}`.
- **API-Key Redaction:** Keys are scrubbed from `toString()`, `JSON.stringify()`, `util.inspect()`, error messages, and response snippets. Underlying transport errors are never attached to `Error.cause`.

## Development

```bash
npm run build
npm test
npm run typecheck
```
