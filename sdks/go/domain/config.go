package domain

import (
	"fmt"
	"regexp"
	"strings"
	"time"
)

const (
	// DefaultBaseURL is the default DoodStream REST API base URL.
	DefaultBaseURL = "https://doodapi.co/api"
	// DefaultEmbedBaseURL is the default DoodStream embed origin URL.
	DefaultEmbedBaseURL = "https://dood.so"
	// DefaultTimeout is the default timeout for standard API requests.
	DefaultTimeout = 30 * time.Second
	// DefaultUploadTimeout is the default timeout for streaming multipart uploads.
	DefaultUploadTimeout = 10 * time.Minute
	// DefaultMaxRetries is the default number of automatic retries on eligible errors.
	DefaultMaxRetries = 3
	// DefaultBaseDelay is the default initial exponential backoff delay.
	DefaultBaseDelay = 500 * time.Millisecond
	// DefaultMaxDelay is the default maximum exponential backoff delay.
	DefaultMaxDelay = 30 * time.Second
	// DefaultJitterFactor is the default multiplicative jitter fraction (0..1).
	DefaultJitterFactor = 0.25
	// DefaultUserAgent is the default User-Agent header sent with SDK requests.
	DefaultUserAgent = "doodstream-go/1.0.0"

	redactedPlaceholder = "[REDACTED]"
)

var (
	configQueryKeyPattern = regexp.MustCompile(`(?i)([?&](?:api_key|key)=)([^&\s"'#]*)`)
	configBareKeyPattern  = regexp.MustCompile(`(\?)([^=&\s"'#]+)(?:$|[\s"'#])`)
)

// RetryPolicy configures idempotency-safe exponential backoff retries.
type RetryPolicy struct {
	MaxRetries   int
	BaseDelay    time.Duration
	MaxDelay     time.Duration
	JitterFactor float64
}

// DefaultRetryPolicy returns the recommended DoodStream retry policy.
func DefaultRetryPolicy() RetryPolicy {
	return RetryPolicy{
		MaxRetries:   DefaultMaxRetries,
		BaseDelay:    DefaultBaseDelay,
		MaxDelay:     DefaultMaxDelay,
		JitterFactor: DefaultJitterFactor,
	}
}

// Config holds client configuration values.
// String and GoString redact sensitive API key material.
type Config struct {
	APIKey        string
	BaseURL       string
	EmbedBaseURL  string
	Timeout       time.Duration
	UploadTimeout time.Duration
	RetryPolicy   RetryPolicy
	UserAgent     string
}

// String returns a safe string representation with the API key redacted.
func (c Config) String() string {
	apiKeyDisplay := ""
	if c.APIKey != "" {
		apiKeyDisplay = redactedPlaceholder
	}
	return fmt.Sprintf(
		"Config{APIKey:%q, BaseURL:%q, EmbedBaseURL:%q, Timeout:%s, UploadTimeout:%s, RetryPolicy:{MaxRetries:%d, BaseDelay:%s, MaxDelay:%s, JitterFactor:%g}, UserAgent:%q}",
		apiKeyDisplay,
		redactConfigURL(c.BaseURL, c.APIKey),
		redactConfigURL(c.EmbedBaseURL, c.APIKey),
		c.Timeout,
		c.UploadTimeout,
		c.RetryPolicy.MaxRetries,
		c.RetryPolicy.BaseDelay,
		c.RetryPolicy.MaxDelay,
		c.RetryPolicy.JitterFactor,
		c.UserAgent,
	)
}

// GoString implements fmt.GoStringer with the API key redacted.
func (c Config) GoString() string {
	return c.String()
}

func redactConfigURL(raw, apiKey string) string {
	if raw == "" {
		return ""
	}
	out := raw
	if apiKey != "" {
		out = strings.ReplaceAll(out, apiKey, redactedPlaceholder)
	}
	out = configQueryKeyPattern.ReplaceAllString(out, "${1}"+redactedPlaceholder)
	out = configBareKeyPattern.ReplaceAllStringFunc(out, func(m string) string {
		// Preserve trailing delimiter if present.
		last := m[len(m)-1]
		if last == ' ' || last == '\t' || last == '\n' || last == '\r' || last == '"' || last == '\'' || last == '#' {
			return "?" + redactedPlaceholder + string(last)
		}
		return "?" + redactedPlaceholder
	})
	return out
}
