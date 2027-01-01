# doodstream-sdk

Clean-architecture sync and async Python SDK (`3.12–3.15`) for the [DoodStream API](https://doodstream.com/api-docs), built with `httpx` and Pydantic v2 frozen models.

## Features

- Complete coverage of all **21 DoodStream HTTP operations** (Account, Upload, Remote Upload, Folders, Files) plus **3 zero-network Embed Extras builders** and `build_embed_url`.
- Both **`DoodStreamClient`** (sync context manager) and **`AsyncDoodStreamClient`** (async context manager) sharing pure validation, quirk-parsing, redaction, and `ExtrasService` logic.
- Immutable Pydantic v2 models (`ConfigDict(frozen=True)`) returned **unwrapped** directly from service methods.
- Handles all documented DoodStream API quirks (string/int envelope `status`, API-level errors in HTTP 200, `premim_expire` typo with `premium_expire` fallback, `"unlimited"` storage, empty `{}` stats, string booleans, reserved `"public"` field mapped to `is_public`, `folder/list` omitted/null lists, polymorphic `search/videos`).
- Streaming chunked multipart uploads (`file_path`, non-seekable `file_obj`, or replayable `stream_factory`) without buffering entire videos into RAM.
- Idempotency-safe retry with exponential backoff, jitter, and `Retry-After` (seconds or HTTP-date):
  - `429` (HTTP or API-level) retried on all GET endpoints and **only replayable** `POST {uploadServerUrl}` uploads (reusing the same `uploadServerUrl`).
  - Transient `5xx` retried **only** on the 13 idempotent read endpoints.
- Strict API-key redaction in `DoodStreamConfig.__repr__` / `__str__`, error messages, JSON snippets, query params, bare `?{api_key}` upload URLs, and suppressed exception chaining (`from None`).
- Optional client-side rate-limiter hook (disabled by default).

## Installation

```bash
pip install doodstream-sdk
# or
uv add doodstream-sdk
```

## Quick Start (Sync)

```python
from doodstream_sdk import DoodStreamClient, DoodStreamConfig, SubtitleTrack

config = DoodStreamConfig(api_key="YOUR_API_KEY")

with DoodStreamClient(config=config) as client:
    info = client.account.get_info()
    print(info.email, info.storage_used, info.is_storage_unlimited)

    page = client.files.list(page=1, per_page=50, created=60)
    for item in page.files:
        print(item.file_code, item.title, item.is_public)

    # Streaming upload from path (automatically retried on 429)
    uploaded = client.upload.upload_file("video.mp4", folder_id="0")
    print(uploaded[0].file_code, uploaded[0].protected_embed)

    # Zero-network embed extras URL builder (rewrites mirror hosts to embed_base_url)
    embed_url = client.extras.build_embed_url(
        "https://dood.re/e/abc123",
        poster_url="https://cdn.example.com/poster.jpg",
        subtitles=[SubtitleTrack(file_url="https://cdn.example.com/en.vtt", label="English")],
    )
    print(embed_url)
```

## Quick Start (Async)

```python
import asyncio
from doodstream_sdk import AsyncDoodStreamClient, DoodStreamConfig

async def main() -> None:
    config = DoodStreamConfig(api_key="YOUR_API_KEY")
    async with AsyncDoodStreamClient(config=config) as client:
        info = await client.account.get_info()
        print(info.email, info.balance)

        uploaded = await client.upload.upload_file("video.mp4")
        print(uploaded[0].file_code)

asyncio.run(main())
```

## Streaming Upload Sources

All upload methods (`upload_file`, `upload_to_server`) accept **exactly one** source:

- `file_path: str | Path` — streams from disk in 64 KiB chunks; **replayable** on `429`.
- `stream_factory: Callable[[], IO[bytes]]` — opens a fresh stream per attempt; **replayable** on `429`.
- `file_obj: IO[bytes]` — streams directly in 64 KiB chunks without buffering in RAM; **not retried** on `429`.

## Configuration Defaults

| Option | Default |
|---|---|
| `base_url` | `"https://doodapi.co/api"` |
| `embed_base_url` | `"https://dood.so"` |
| `timeout` | `30.0` seconds |
| `upload_timeout` | `600.0` seconds |
| `retry_policy.max_retries` | `3` |
| `retry_policy.base_delay` | `0.5` seconds |
| `retry_policy.max_delay` | `30.0` seconds |
| `retry_policy.jitter_factor` | `0.25` |
| `rate_limiter` / `async_rate_limiter` | `None` (disabled by default) |

## Error Hierarchy

- `DoodStreamError`
  - `ValidationError` — invalid input caught before any network request
  - `AuthenticationError` — missing/blank key, HTTP/API `401`/`403`, or invalid-key message
  - `RateLimitError` — HTTP/API `429` (exposes `retry_after: float | None`)
  - `NotFoundError` — HTTP/API `404`
  - `ApiError` — non-200 HTTP/envelope response or non-JSON CDN error (exposes `status`, `api_message`, `server_time`, `body_snippet`)
  - `NetworkError` — timeouts (`is_timeout=True`), DNS/TLS/transport failures (raw cause suppressed to avoid secret leakage)

## Development & Testing

```bash
uv --directory sdks/python run pytest -v
```
