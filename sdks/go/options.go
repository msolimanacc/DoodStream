package doodstream

import (
	"net/http"
	"time"

	"github.com/msolimanacc/DoodStream/sdks/go/domain"
)

type clientOptions struct {
	config         domain.Config
	httpClient     *http.Client
	retryPolicySet bool
	sleeper        domain.Sleeper
	rateLimiter    domain.RateLimiter
	randFn         func() float64
}

// Option customizes a Client created by NewClient.
type Option func(*clientOptions)

// WithBaseURL sets the DoodStream API base URL (trailing slash stripped).
func WithBaseURL(baseURL string) Option {
	return func(o *clientOptions) {
		o.config.BaseURL = baseURL
	}
}

// WithEmbedBaseURL sets the embed base URL used by Extras URL builders (trailing slash stripped).
func WithEmbedBaseURL(embedBaseURL string) Option {
	return func(o *clientOptions) {
		o.config.EmbedBaseURL = embedBaseURL
	}
}

// WithHTTPClient supplies a custom *http.Client to reuse for all API and upload requests.
func WithHTTPClient(client *http.Client) Option {
	return func(o *clientOptions) {
		o.httpClient = client
	}
}

// WithTimeout sets the timeout for standard API GET requests.
func WithTimeout(timeout time.Duration) Option {
	return func(o *clientOptions) {
		o.config.Timeout = timeout
	}
}

// WithUploadTimeout sets the timeout for streaming multipart uploads.
func WithUploadTimeout(timeout time.Duration) Option {
	return func(o *clientOptions) {
		o.config.UploadTimeout = timeout
	}
}

// WithRetryPolicy configures retry count, exponential backoff base/max delay, and jitter.
func WithRetryPolicy(policy domain.RetryPolicy) Option {
	return func(o *clientOptions) {
		o.config.RetryPolicy = policy
		o.retryPolicySet = true
	}
}

// WithUserAgent sets the User-Agent header sent with requests.
func WithUserAgent(userAgent string) Option {
	return func(o *clientOptions) {
		o.config.UserAgent = userAgent
	}
}

// WithSleeper overrides the retry sleep function (useful for deterministic unit tests).
func WithSleeper(sleeper domain.Sleeper) Option {
	return func(o *clientOptions) {
		o.sleeper = sleeper
	}
}

// WithRateLimiter attaches an optional client-side rate-limiter hook invoked before each request attempt.
// Disabled by default.
func WithRateLimiter(limiter domain.RateLimiter) Option {
	return func(o *clientOptions) {
		o.rateLimiter = limiter
	}
}

// WithRandFloat64 overrides the jitter RNG source returning values in [0, 1).
func WithRandFloat64(fn func() float64) Option {
	return func(o *clientOptions) {
		o.randFn = fn
	}
}
