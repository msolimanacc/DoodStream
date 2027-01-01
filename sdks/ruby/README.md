# DoodStream Ruby SDK (`doodstream-sdk`)

Modern Ruby SDK for the DoodStream API featuring immutable `Data.define` models, Faraday streaming multipart uploads, strict envelope validation, idempotency-safe retries, API-key redaction, and zero-network embed extras URL builders.

## Requirements

- **Recommended:** Ruby 3.4+ (CI matrix targets Ruby **3.4**, **4.0**, and **4.1**)
- **Compatibility floor:** Ruby `>= 3.2` (`Data.define` introduced in Ruby 3.2)
- Runtime dependencies: `faraday ~> 2.10`, `faraday-multipart ~> 1.0`

## Installation

```bash
gem install doodstream-sdk
```

Or in a `Gemfile`:

```ruby
gem "doodstream-sdk", "~> 1.0"
```

## Quick Start

```ruby
require "doodstream_sdk"

client = DoodStreamSDK::Client.new(api_key: ENV.fetch("DOODSTREAM_API_KEY"))

info = client.account.info
puts "#{info.email} | balance=#{info.balance} | unlimited=#{info.is_storage_unlimited}"

# List files with pagination and calendar-validated `created` filter
page = client.files.list(page: 1, per_page: 50, created: "2026-01-01 00:00:00")
page.files.each do |file|
  puts "#{file.file_code}: #{file.title} (public=#{file.is_public})"
end
```

## Streaming Uploads

Redirect-following middleware is intentionally disabled on uploads so `307`/`308` responses cannot silently replay a consumed `IO` stream.

```ruby
# 1. Replayable upload from a local path (re-opens per 429 retry, closes every handle)
uploaded = client.upload.upload_file_from_path("/path/to/video.mp4", fld_id: "0")

# 2. Replayable upload from a callable factory (retries on 429 reusing upload server URL)
uploaded = client.upload.upload_file_replayable(
  -> { File.open("/path/to/video.mp4", "rb") },
  filename: "video.mp4",
  content_type: "video/mp4"
)

# 3. Non-replayable streaming IO (e.g. IO.pipe — never buffered into RAM, never retried on 429)
read_io, write_io = IO.pipe
# ... write asynchronously to write_io ...
uploaded = client.upload.upload_file(read_io, filename: "stream.mp4")
```

## Zero-Network Embed Extras

```ruby
extras = client.extras # or DoodStreamSDK::ExtrasService.new("https://dood.so")

splash_url = extras.build_remote_splash_url("https://dood.re/e/abc123", "https://cdn.example.com/poster.jpg")

subs_url = extras.build_remote_subtitles_url("abc123", [
  DoodStreamSDK::SubtitleTrack.new(file_url: "https://cdn.example.com/en.vtt", label: "English")
])

embed_url = extras.build_embed_url(
  "abc123",
  poster_url: "https://cdn.example.com/poster.jpg",
  subtitle_json_url: "https://cdn.example.com/subs.json"
)
```

## Development & Tests

```bash
cd sdks/ruby
bundle config set --local path vendor/bundle
bundle install
bundle exec rspec
```
