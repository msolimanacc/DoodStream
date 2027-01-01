# DoodStream Elixir SDK (`doodstream_sdk`)

Idiomatic Elixir **1.18–1.20** / OTP **27–29** SDK for the DoodStream HTTP API, powered by [`Req`](https://hex.pm/packages/req) (`~> 0.7`) and Elixir's built-in `JSON` module (no `Jason` dependency required).

## Installation

Add `doodstream_sdk` to your dependencies in `mix.exs`:

```elixir
def deps do
  [
    {:doodstream_sdk, "~> 1.0"}
  ]
end
```

## Quick Start

```elixir
client = DoodStreamSDK.new(System.fetch_env!("DOODSTREAM_API_KEY"))

{:ok, info} = DoodStreamSDK.Account.info(client)
{:ok, page} = DoodStreamSDK.Files.list(client, per_page: 25)
{:ok, uploaded} = DoodStreamSDK.Upload.upload_file_from_path(client, "/path/to/video.mp4")
```

All API and `Extras` functions return `{:ok, result} | {:error, %DoodStreamSDK.Error{}}` where `error.type` is one of:

- `:validation`
- `:authentication`
- `:rate_limit`
- `:not_found`
- `:api`
- `:network`

## Configuration

```elixir
client =
  DoodStreamSDK.new(api_key,
    base_url: "https://doodapi.co/api",
    embed_base_url: "https://dood.so",
    timeout_ms: 30_000,
    upload_timeout_ms: 600_000,
    retry_policy: [
      max_retries: 3,
      base_delay_ms: 500,
      max_delay_ms: 30_000,
      max_retry_after_ms: 60_000,
      jitter: 0.2
    ],
    rate_limiter: fn -> MyLimiter.acquire() end,
    req_options: [plug: {Req.Test, MyStub}]
  )
```

`Inspect` protocol implementations on `DoodStreamSDK.Client`, `DoodStreamSDK.Domain.Config`, `DoodStreamSDK.Infrastructure.ReqTransport`, and `DoodStreamSDK.Infrastructure.RetryTransport` always redact `api_key`.

## Streaming Uploads

- `DoodStreamSDK.Upload.upload_file_from_path/3` streams chunks via `File.stream!(path, 65_536)` and replays on `429` reusing the same `upload_server_url`.
- `DoodStreamSDK.Upload.upload_file/4` accepts any single-pass `Enumerable` (never buffered into RAM, never retried on `429` or `5xx`).
- `DoodStreamSDK.Upload.upload_file_replayable/4` accepts a 0-arity factory returning a fresh `Enumerable` per attempt (retried only on `429`, reusing the same `upload_server_url`).

## Modules

- `DoodStreamSDK.Account` — `info/1`, `stats/2`, `dmca_list/2`
- `DoodStreamSDK.Upload` — `server/1`, `upload_file_from_path/3`, `upload_file/4`, `upload_file_replayable/4`, `clone_file/3`
- `DoodStreamSDK.RemoteUpload` — `add/3`, `list/1`, `status/2`, `slots/1`, `perform_actions/2`, `restart_errors/1`, `clear_errors/1`, `clear_all/1`, `delete_transfer/2`
- `DoodStreamSDK.Folders` — `create/3`, `rename/3`, `list/2`
- `DoodStreamSDK.Files` — `list/2`, `check/2`, `info/2`, `images/2`, `rename/3`, `move/3`, `search/2`
- `DoodStreamSDK.Extras` — pure zero-network URL builders: `extract_file_code/1`, `build_remote_splash_url/2,3`, `build_remote_subtitles_url/2,3`, `build_remote_subtitle_json_url/2,3`, `build_embed_url/2,3`

## Testing

```bash
mix deps.get
mix test
```

> All contract tests use `Req.Test` with the 33 canonical fixtures under `../../spec/fixtures/`.
