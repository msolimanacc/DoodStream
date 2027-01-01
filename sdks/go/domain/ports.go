package domain

import (
	"context"
	"io"
	"time"
)

// HTTPResponse is a normalized raw HTTP response returned by HTTPTransport.
type HTTPResponse struct {
	StatusCode  int
	Body        []byte
	RetryAfter  *time.Duration
	ContentType string
}

// MultipartFilePart describes a streaming file upload part.
// If Replayable is true, Open must return a fresh reader for each attempt.
// If Replayable is false, Reader is consumed once and never buffered or retried.
type MultipartFilePart struct {
	FieldName   string
	FileName    string
	ContentType string
	Open        func() (io.ReadCloser, error)
	Reader      io.Reader
	Replayable  bool
}

// HTTPTransport defines the transport port used by application services.
type HTTPTransport interface {
	Get(ctx context.Context, path string, query map[string]string, idempotent bool) (*HTTPResponse, error)
	PostMultipart(ctx context.Context, absoluteURL string, fields map[string]string, filePart MultipartFilePart) (*HTTPResponse, error)
}

// Sleeper pauses for d or returns early if ctx is canceled.
type Sleeper func(ctx context.Context, d time.Duration) error

// RateLimiter is an optional client-side pacing hook invoked before each request attempt.
type RateLimiter interface {
	Wait(ctx context.Context) error
}
