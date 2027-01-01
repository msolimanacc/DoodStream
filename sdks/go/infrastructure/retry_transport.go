package infrastructure

import (
	"context"
	"math"
	"math/rand"
	"sync"
	"time"

	"github.com/msolimanacc/DoodStream/sdks/go/domain"
)

// RetryTransport wraps a domain.HTTPTransport with idempotency-safe retries:
//   - HTTP 429 and API-level 429 are retried on ALL GET endpoints and on replayable POST uploads.
//   - Transient 5xx (500, 502, 503, 504) are retried ONLY on idempotent GET endpoints.
//   - Non-replayable POST uploads are never retried and never buffered.
type RetryTransport struct {
	inner   domain.HTTPTransport
	policy  domain.RetryPolicy
	apiKey  string
	sleeper domain.Sleeper
	randMu  sync.Mutex
	randFn  func() float64
}

// NewRetryTransport creates a RetryTransport decorating inner.
func NewRetryTransport(
	inner domain.HTTPTransport,
	policy domain.RetryPolicy,
	apiKey string,
	sleeper domain.Sleeper,
	randFn func() float64,
) *RetryTransport {
	if policy.MaxRetries < 0 {
		policy.MaxRetries = 0
	}
	if policy.BaseDelay <= 0 && policy.MaxRetries > 0 {
		policy.BaseDelay = domain.DefaultBaseDelay
	}
	if policy.MaxDelay <= 0 {
		policy.MaxDelay = domain.DefaultMaxDelay
	}
	if policy.JitterFactor < 0 {
		policy.JitterFactor = 0
	}
	if sleeper == nil {
		sleeper = defaultSleeper
	}
	if randFn == nil {
		r := rand.New(rand.NewSource(time.Now().UnixNano()))
		randFn = r.Float64
	}
	return &RetryTransport{
		inner:   inner,
		policy:  policy,
		apiKey:  apiKey,
		sleeper: sleeper,
		randFn:  randFn,
	}
}

func defaultSleeper(ctx context.Context, d time.Duration) error {
	if d <= 0 {
		return ctx.Err()
	}
	t := time.NewTimer(d)
	defer t.Stop()
	select {
	case <-ctx.Done():
		return ctx.Err()
	case <-t.C:
		return nil
	}
}

func isTransient5xx(status int) bool {
	return status == 500 || status == 502 || status == 503 || status == 504
}

func isRateLimitedResponse(resp *domain.HTTPResponse) bool {
	if resp == nil {
		return false
	}
	if resp.StatusCode == 429 {
		return true
	}
	if resp.StatusCode >= 200 && resp.StatusCode < 300 {
		return isAPILevelRateLimit(resp.Body)
	}
	return false
}

func (rt *RetryTransport) computeDelay(attempt int, retryAfter *time.Duration) time.Duration {
	if retryAfter != nil {
		if *retryAfter < 0 {
			return 0
		}
		return *retryAfter
	}
	exp := float64(rt.policy.BaseDelay) * math.Pow(2, float64(attempt))
	maxD := float64(rt.policy.MaxDelay)
	if maxD > 0 && exp > maxD {
		exp = maxD
	}
	if rt.policy.JitterFactor > 0 {
		rt.randMu.Lock()
		sample := rt.randFn()
		rt.randMu.Unlock()
		if sample < 0 {
			sample = 0
		}
		if sample > 1 {
			sample = 1
		}
		exp = exp * (1 + rt.policy.JitterFactor*sample)
		if maxD > 0 && exp > maxD {
			exp = maxD
		}
	}
	if exp < 0 {
		return 0
	}
	return time.Duration(exp)
}

func (rt *RetryTransport) sleep(ctx context.Context, attempt int, retryAfter *time.Duration) error {
	delay := rt.computeDelay(attempt, retryAfter)
	if err := rt.sleeper(ctx, delay); err != nil {
		msg, isTimeout, safeCause := SanitizeTransportError(err, rt.apiKey)
		return &domain.NetworkError{Message: msg, Timeout: isTimeout, Cause: safeCause}
	}
	return nil
}

// Get retries 429 on all endpoints and transient 5xx only when idempotent is true.
func (rt *RetryTransport) Get(ctx context.Context, path string, query map[string]string, idempotent bool) (*domain.HTTPResponse, error) {
	for attempt := 0; ; attempt++ {
		if err := ctx.Err(); err != nil {
			msg, isTimeout, safeCause := SanitizeTransportError(err, rt.apiKey)
			return nil, &domain.NetworkError{Message: msg, Timeout: isTimeout, Cause: safeCause}
		}

		resp, err := rt.inner.Get(ctx, path, query, idempotent)
		if err != nil {
			return nil, err
		}

		shouldRetry := isRateLimitedResponse(resp) || (idempotent && isTransient5xx(resp.StatusCode))
		if !shouldRetry || attempt >= rt.policy.MaxRetries {
			return resp, nil
		}

		if err := rt.sleep(ctx, attempt, resp.RetryAfter); err != nil {
			return nil, err
		}
	}
}

// PostMultipart retries ONLY on 429 and ONLY when filePart.Replayable is true,
// reusing the exact same absoluteURL. Never retries on 5xx or non-replayable streams.
func (rt *RetryTransport) PostMultipart(ctx context.Context, absoluteURL string, fields map[string]string, filePart domain.MultipartFilePart) (*domain.HTTPResponse, error) {
	if !filePart.Replayable {
		return rt.inner.PostMultipart(ctx, absoluteURL, fields, filePart)
	}
	for attempt := 0; ; attempt++ {
		if err := ctx.Err(); err != nil {
			msg, isTimeout, safeCause := SanitizeTransportError(err, rt.apiKey)
			return nil, &domain.NetworkError{Message: msg, Timeout: isTimeout, Cause: safeCause}
		}

		resp, err := rt.inner.PostMultipart(ctx, absoluteURL, fields, filePart)
		if err != nil {
			return nil, err
		}

		if !isRateLimitedResponse(resp) || attempt >= rt.policy.MaxRetries {
			return resp, nil
		}

		if err := rt.sleep(ctx, attempt, resp.RetryAfter); err != nil {
			return nil, err
		}
	}
}
