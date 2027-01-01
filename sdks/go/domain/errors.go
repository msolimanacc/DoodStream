package domain

import (
	"fmt"
	"time"
)

// DoodStreamError is implemented by all typed SDK errors.
type DoodStreamError interface {
	error
	doodStreamError()
}

// ValidationError indicates invalid caller input rejected before any network call.
type ValidationError struct {
	Message string
	Param   string
}

func (e *ValidationError) doodStreamError() {}

func (e *ValidationError) Error() string {
	if e.Param != "" {
		return fmt.Sprintf("doodstream: validation error (%s): %s", e.Param, e.Message)
	}
	return fmt.Sprintf("doodstream: validation error: %s", e.Message)
}

// AuthenticationError indicates a missing/invalid API key or HTTP/API 401/403 response.
type AuthenticationError struct {
	Message     string
	Status      int
	APIMessage  string
	ServerTime  string
	BodySnippet string
}

func (e *AuthenticationError) doodStreamError() {}

func (e *AuthenticationError) Error() string {
	if e.Status > 0 {
		return fmt.Sprintf("doodstream: authentication error (status %d): %s", e.Status, e.Message)
	}
	return fmt.Sprintf("doodstream: authentication error: %s", e.Message)
}

// RateLimitError indicates an HTTP or API-level 429 rate limit response.
type RateLimitError struct {
	Message     string
	Status      int
	APIMessage  string
	ServerTime  string
	BodySnippet string
	RetryAfter  *time.Duration
}

func (e *RateLimitError) doodStreamError() {}

func (e *RateLimitError) Error() string {
	if e.RetryAfter != nil {
		return fmt.Sprintf("doodstream: rate limit exceeded (status %d, retry after %s): %s", e.Status, *e.RetryAfter, e.Message)
	}
	return fmt.Sprintf("doodstream: rate limit exceeded (status %d): %s", e.Status, e.Message)
}

// NotFoundError indicates an HTTP or API-level 404 response.
type NotFoundError struct {
	Message     string
	Status      int
	APIMessage  string
	ServerTime  string
	BodySnippet string
}

func (e *NotFoundError) doodStreamError() {}

func (e *NotFoundError) Error() string {
	return fmt.Sprintf("doodstream: not found (status %d): %s", e.Status, e.Message)
}

// APIError indicates any non-200 HTTP/envelope error or unexpected response payload.
type APIError struct {
	Message     string
	Status      int
	APIMessage  string
	ServerTime  string
	BodySnippet string
}

func (e *APIError) doodStreamError() {}

func (e *APIError) Error() string {
	if e.Status > 0 {
		return fmt.Sprintf("doodstream: API error (status %d): %s", e.Status, e.Message)
	}
	return fmt.Sprintf("doodstream: API error: %s", e.Message)
}

// NetworkError indicates a transport, DNS, TLS, timeout, or context cancellation failure.
// Cause never wraps a raw *url.Error containing an unredacted query string.
type NetworkError struct {
	Message string
	Timeout bool
	Cause   error
}

func (e *NetworkError) doodStreamError() {}

func (e *NetworkError) Error() string {
	if e.Timeout {
		return fmt.Sprintf("doodstream: network timeout: %s", e.Message)
	}
	return fmt.Sprintf("doodstream: network error: %s", e.Message)
}

// Unwrap returns the sanitized underlying cause, if any.
func (e *NetworkError) Unwrap() error {
	return e.Cause
}
