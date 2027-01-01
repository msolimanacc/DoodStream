# DoodStream Go SDK (`github.com/msolimanacc/DoodStream/sdks/go`)

Zero-dependency, idiomatic Go SDK for the [DoodStream API](https://doodstream.com/api-docs) covering all **21 HTTP operations** and **4 zero-network embed URL builders**.

- **Module:** `github.com/msolimanacc/DoodStream/sdks/go` (`v1.0.0`, no `/v2` suffix)
- **Dependencies:** Standard library only (`net/http`, `encoding/json`, `io.Pipe`, `mime/multipart`, `net/url`, `context`, `errors`)
- **Compatibility:** Written for Go `1.24`–`1.27` (`go.mod` currently specifies `go 1.24` for local compatibility; CI verifies Go `1.26` & `1.27`)

## Installation

```bash
go get github.com/msolimanacc/DoodStream/sdks/go@v1.0.0
```

## Quick Start

```go
package main

import (
	"context"
	"fmt"
	"log"
	"os"

	doodstream "github.com/msolimanacc/DoodStream/sdks/go"
)

func main() {
	client, err := doodstream.NewClient(
		os.Getenv("DOODSTREAM_API_KEY"),
		doodstream.WithBaseURL("https://doodapi.co/api"),
		doodstream.WithEmbedBaseURL("https://dood.so"),
	)
	if err != nil {
		log.Fatal(err)
	}
	defer client.Close()

	ctx := context.Background()

	info, err := client.Account.GetInfo(ctx)
	if err != nil {
		log.Fatal(err)
	}
	fmt.Printf("Email: %s, Balance: %s, Unlimited: %v\n", info.Email, info.Balance, info.IsStorageUnlimited)

	// Streaming upload from disk (io.Pipe + mime/multipart, zero full-file RAM buffering, replayable on 429)
	uploaded, err := client.Upload.UploadFileFromPath(ctx, "video.mp4", "")
	if err != nil {
		log.Fatal(err)
	}
	fmt.Println("Uploaded file code:", uploaded[0].FileCode)

	// Pure, zero-network embed extras builder (rewrites mirror origins to EmbedBaseURL)
	embedURL, err := client.Extras.BuildEmbedURL("https://dood.re/e/"+uploaded[0].FileCode, doodstream.EmbedURLOptions{
		PosterURL: "https://example.com/poster.jpg",
		Subtitles: []doodstream.SubtitleTrack{
			{FileURL: "https://example.com/en.vtt", Label: "English"},
		},
	})
	if err != nil {
		log.Fatal(err)
	}
	fmt.Println("Embed URL:", embedURL)
}
```

## Streaming Uploads & Retry Semantics

- `client.Upload.UploadFileFromPath(ctx, filePath, folderID)` — streams directly from disk via `io.Pipe` + `mime/multipart` and is **replayable on HTTP/API `429`** (reusing the same `uploadServerUrl`).
- `client.Upload.UploadFileReplayable(ctx, filename, factory, folderID)` — streams from `func() (io.ReadCloser, error)`; replayable on `429`.
- `client.Upload.UploadFile(ctx, filename, reader, folderID)` — streams a non-seekable `io.Reader` once; **never buffered** and **never retried**.
- Low-level helpers: `GetUploadServer`, `UploadToServer`, `UploadToServerReplayable`, `CloneFile`.

### Idempotency-Safe Retry Matrix

Default policy: `MaxRetries: 3`, `BaseDelay: 500ms`, exponential backoff + jitter, honoring `Retry-After` (delta-seconds or HTTP-date).

| Condition | Retry Behavior |
|---|---|
| HTTP `429` or API-level `status: "429"` | Retried on **all** GET endpoints and **replayable** POST uploads (reusing `uploadServerUrl`) |
| Transient `5xx` (`500`, `502`, `503`, `504`) | Retried **only** on the 13 idempotent read endpoints — **never** on mutating GETs or POST uploads |

Optional client-side rate limiting is supported via `doodstream.WithRateLimiter(limiter)` (disabled by default).

## Error Handling & API-Key Redaction

All errors support `errors.As`:

- `*doodstream.ValidationError`
- `*doodstream.AuthenticationError`
- `*doodstream.RateLimitError` (exposes `RetryAfter *time.Duration`)
- `*doodstream.NotFoundError`
- `*doodstream.APIError` (exposes `Status`, `APIMessage`, `ServerTime`, `BodySnippet`)
- `*doodstream.NetworkError` (sanitized; never wraps raw `*url.Error` containing `?key=`)

`Config.String()`, `Config.GoString()`, and all error messages/snippets redact `key=`, `api_key=`, JSON `"api_key"`/`"key"` fields, bare `?{api_key}`, and exact key literals.

## Services

- `client.Account`: `GetInfo`, `GetStats`, `ListDmca`
- `client.Upload`: `GetUploadServer`, `UploadToServer`, `UploadToServerReplayable`, `UploadFile`, `UploadFileReplayable`, `UploadFileFromPath`, `CloneFile`
- `client.RemoteUpload`: `Add`, `List`, `GetStatus`, `GetSlots`, `PerformActions`, `RestartErrors`, `ClearErrors`, `ClearAll`, `DeleteTransfer`
- `client.Folders`: `Create`, `Rename`, `List`
- `client.Files`: `List`, `CheckStatus`, `GetInfo`, `GetImages`, `Rename`, `Move`, `Search`
- `client.Extras`: `ExtractFileCode`, `BuildRemoteSplashURL`, `BuildRemoteSubtitlesURL`, `BuildRemoteSubtitleJSONURL`, `BuildEmbedURL`

## Running Tests

```bash
cd sdks/go
go vet ./...
go test -race -v ./...
```
