package doodstream_test

import (
	"context"
	"errors"
	"fmt"
	"math"
	"net/http"
	"net/http/httptest"
	"strconv"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	doodstream "github.com/msolimanacc/DoodStream/sdks/go"
	"github.com/msolimanacc/DoodStream/sdks/go/infrastructure"
)

type countingLimiter struct {
	calls atomic.Int32
}

func (l *countingLimiter) Wait(ctx context.Context) error {
	l.calls.Add(1)
	return ctx.Err()
}

func TestRetry429OnAllEndpointsAndRetryAfter(t *testing.T) {
	ctx := context.Background()

	t.Run("API-level 429 retries on mutating GET", func(t *testing.T) {
		var attempts atomic.Int32
		var sleeps []time.Duration
		srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			if attempts.Add(1) == 1 {
				w.Header().Set("Retry-After", "2")
				_, _ = w.Write(loadFixture(t, "error_rate_limit_429_string_status.json"))
				return
			}
			_, _ = w.Write(loadFixture(t, "folder_create.json"))
		}))
		defer srv.Close()

		client, err := doodstream.NewClient(
			testAPIKey,
			doodstream.WithBaseURL(srv.URL+"/api"),
			doodstream.WithSleeper(func(ctx context.Context, d time.Duration) error {
				sleeps = append(sleeps, d)
				return nil
			}),
		)
		if err != nil {
			t.Fatalf("NewClient failed: %v", err)
		}
		created, err := client.Folders.Create(ctx, "Test", "")
		if err != nil {
			t.Fatalf("unexpected error: %v", err)
		}
		if created.FolderID != "1234567" {
			t.Errorf("unexpected folder ID: %q", created.FolderID)
		}
		if attempts.Load() != 2 {
			t.Errorf("expected 2 attempts, got %d", attempts.Load())
		}
		if len(sleeps) != 1 || sleeps[0] != 2*time.Second {
			t.Errorf("expected Retry-After sleep of 2s, got %v", sleeps)
		}
	})

	t.Run("HTTP 429 with HTTP-date Retry-After", func(t *testing.T) {
		var attempts atomic.Int32
		var sleeps []time.Duration
		srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			if attempts.Add(1) == 1 {
				w.Header().Set("Retry-After", time.Now().UTC().Add(3*time.Second).Format(http.TimeFormat))
				w.WriteHeader(http.StatusTooManyRequests)
				_, _ = w.Write([]byte(`{"msg":"Too Many Requests","status":429}`))
				return
			}
			_, _ = w.Write(loadFixture(t, "upload_server.json"))
		}))
		defer srv.Close()

		client, err := doodstream.NewClient(
			testAPIKey,
			doodstream.WithBaseURL(srv.URL+"/api"),
			doodstream.WithSleeper(func(ctx context.Context, d time.Duration) error {
				sleeps = append(sleeps, d)
				return nil
			}),
		)
		if err != nil {
			t.Fatalf("NewClient failed: %v", err)
		}
		if _, err := client.Upload.GetUploadServer(ctx); err != nil {
			t.Fatalf("unexpected error: %v", err)
		}
		if len(sleeps) != 1 || sleeps[0] < 500*time.Millisecond || sleeps[0] > 5*time.Second {
			t.Errorf("unexpected HTTP-date sleep duration: %v", sleeps)
		}
	})

	t.Run("ParseRetryAfter guards NaN Inf and negative", func(t *testing.T) {
		now := time.Date(2027, 1, 1, 12, 0, 0, 0, time.UTC)
		for _, bad := range []string{"", "NaN", "Inf", "-Inf", "not-a-date"} {
			if d := infrastructure.ParseRetryAfter(bad, now); d != nil {
				t.Errorf("expected nil for %q, got %v", bad, *d)
			}
		}
		if d := infrastructure.ParseRetryAfter("-5", now); d == nil || *d != 0 {
			t.Errorf("expected 0s for negative Retry-After, got %v", d)
		}
		if d := infrastructure.ParseRetryAfter("1e30", now); d != nil {
			t.Errorf("expected nil for overflow Retry-After, got %v", *d)
		}
	})

	t.Run("Exponential backoff with jitter and optional RateLimiter hook", func(t *testing.T) {
		var attempts atomic.Int32
		var sleeps []time.Duration
		limiter := &countingLimiter{}
		srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			attempts.Add(1)
			w.WriteHeader(http.StatusTooManyRequests)
			_, _ = w.Write([]byte(`{"msg":"Too Many Requests","status":"429"}`))
		}))
		defer srv.Close()

		client, err := doodstream.NewClient(
			testAPIKey,
			doodstream.WithBaseURL(srv.URL+"/api"),
			doodstream.WithRetryPolicy(doodstream.RetryPolicy{
				MaxRetries:   3,
				BaseDelay:    100 * time.Millisecond,
				MaxDelay:     1 * time.Second,
				JitterFactor: 0.25,
			}),
			doodstream.WithRandFloat64(func() float64 { return 0.5 }),
			doodstream.WithRateLimiter(limiter),
			doodstream.WithSleeper(func(ctx context.Context, d time.Duration) error {
				sleeps = append(sleeps, d)
				return nil
			}),
		)
		if err != nil {
			t.Fatalf("NewClient failed: %v", err)
		}
		_, err = client.Account.GetInfo(ctx)
		var rlErr *doodstream.RateLimitError
		if !errors.As(err, &rlErr) {
			t.Fatalf("expected *RateLimitError, got %T (%v)", err, err)
		}
		if attempts.Load() != 4 || len(sleeps) != 3 {
			t.Errorf("expected 4 attempts and 3 sleeps, got %d and %d", attempts.Load(), len(sleeps))
		}
		if limiter.calls.Load() != 4 {
			t.Errorf("expected 4 rate-limiter Wait calls, got %d", limiter.calls.Load())
		}
		if !(sleeps[0] < sleeps[1] && sleeps[1] < sleeps[2]) {
			t.Errorf("expected increasing exponential delays, got %v", sleeps)
		}
	})
}

func TestIdempotencySafe5xxRetryMatrix(t *testing.T) {
	ctx := context.Background()

	idempotentCalls := []struct {
		name string
		call func(c *doodstream.Client) error
	}{
		{"account/info", func(c *doodstream.Client) error { _, err := c.Account.GetInfo(ctx); return err }},
		{"account/stats", func(c *doodstream.Client) error { _, err := c.Account.GetStats(ctx, nil); return err }},
		{"dmca/list", func(c *doodstream.Client) error { _, err := c.Account.ListDmca(ctx, nil); return err }},
		{"upload/server", func(c *doodstream.Client) error { _, err := c.Upload.GetUploadServer(ctx); return err }},
		{"urlupload/list", func(c *doodstream.Client) error { _, err := c.RemoteUpload.List(ctx); return err }},
		{"urlupload/status", func(c *doodstream.Client) error { _, err := c.RemoteUpload.GetStatus(ctx, "abc"); return err }},
		{"urlupload/slots", func(c *doodstream.Client) error { _, err := c.RemoteUpload.GetSlots(ctx); return err }},
		{"folder/list", func(c *doodstream.Client) error { _, err := c.Folders.List(ctx, nil); return err }},
		{"file/list", func(c *doodstream.Client) error { _, err := c.Files.List(ctx, nil); return err }},
		{"file/check", func(c *doodstream.Client) error { _, err := c.Files.CheckStatus(ctx, "abc"); return err }},
		{"file/info", func(c *doodstream.Client) error { _, err := c.Files.GetInfo(ctx, "abc"); return err }},
		{"file/image", func(c *doodstream.Client) error { _, err := c.Files.GetImages(ctx, "abc"); return err }},
		{"search/videos", func(c *doodstream.Client) error { _, err := c.Files.Search(ctx, "abc"); return err }},
	}

	for _, tc := range idempotentCalls {
		t.Run("idempotent 503 retries "+tc.name, func(t *testing.T) {
			var attempts atomic.Int32
			srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				attempts.Add(1)
				w.WriteHeader(http.StatusServiceUnavailable)
				_, _ = w.Write([]byte(`{"msg":"Service Unavailable","status":503}`))
			}))
			defer srv.Close()

			client, _ := doodstream.NewClient(
				testAPIKey,
				doodstream.WithBaseURL(srv.URL+"/api"),
				doodstream.WithRetryPolicy(doodstream.RetryPolicy{MaxRetries: 2, BaseDelay: time.Millisecond}),
				doodstream.WithSleeper(func(ctx context.Context, d time.Duration) error { return nil }),
			)
			_ = tc.call(client)
			if attempts.Load() != 3 {
				t.Errorf("%s: expected 3 attempts on 503, got %d", tc.name, attempts.Load())
			}
		})
	}

	mutatingCalls := []struct {
		name string
		call func(c *doodstream.Client) error
	}{
		{"folder/create", func(c *doodstream.Client) error { _, err := c.Folders.Create(ctx, "n", ""); return err }},
		{"folder/rename", func(c *doodstream.Client) error { _, err := c.Folders.Rename(ctx, "1", "n"); return err }},
		{"file/rename", func(c *doodstream.Client) error { _, err := c.Files.Rename(ctx, "abc", "n"); return err }},
		{"file/move", func(c *doodstream.Client) error { _, err := c.Files.Move(ctx, "abc", "0"); return err }},
		{"file/clone", func(c *doodstream.Client) error { _, err := c.Upload.CloneFile(ctx, "abc", ""); return err }},
		{"upload/url", func(c *doodstream.Client) error {
			_, err := c.RemoteUpload.Add(ctx, "https://example.com/v.mp4", nil)
			return err
		}},
		{"urlupload/actions", func(c *doodstream.Client) error { _, err := c.RemoteUpload.RestartErrors(ctx); return err }},
	}

	for _, tc := range mutatingCalls {
		t.Run("mutating 503 never retries "+tc.name, func(t *testing.T) {
			var attempts atomic.Int32
			srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				attempts.Add(1)
				w.WriteHeader(http.StatusServiceUnavailable)
				_, _ = w.Write([]byte(`{"msg":"Service Unavailable","status":503}`))
			}))
			defer srv.Close()

			client, _ := doodstream.NewClient(
				testAPIKey,
				doodstream.WithBaseURL(srv.URL+"/api"),
				doodstream.WithRetryPolicy(doodstream.RetryPolicy{MaxRetries: 3, BaseDelay: time.Millisecond}),
				doodstream.WithSleeper(func(ctx context.Context, d time.Duration) error { return nil }),
			)
			_ = tc.call(client)
			if attempts.Load() != 1 {
				t.Errorf("%s: expected 1 attempt on 503 (never retry mutating GET), got %d", tc.name, attempts.Load())
			}
		})
	}
}

func TestAPIKeyRedaction(t *testing.T) {
	t.Run("Config String and GoString redact key", func(t *testing.T) {
		cfg := doodstream.Config{
			APIKey:       testAPIKey,
			BaseURL:      "https://doodapi.co/api?key=" + testAPIKey,
			EmbedBaseURL: "https://dood.so",
		}
		for _, s := range []string{cfg.String(), fmt.Sprintf("%#v", cfg)} {
			if strings.Contains(s, testAPIKey) {
				t.Errorf("Config leaked API key: %s", s)
			}
			if !strings.Contains(s, "[REDACTED]") {
				t.Errorf("expected [REDACTED] placeholder in: %s", s)
			}
		}
	})

	t.Run("RedactAPIKey preserves JSON closing quote and redacts bare query key", func(t *testing.T) {
		cases := []struct {
			in   string
			want string
		}{
			{`{"api_key":"secret-123","status":403}`, `{"api_key":"[REDACTED]","status":403}`},
			{`{"key":"secret-123","ok":false}`, `{"key":"[REDACTED]","ok":false}`},
			{`GET https://doodapi.co/api/account/info?key=secret-123&foo=bar`, `GET https://doodapi.co/api/account/info?key=[REDACTED]&foo=bar`},
			{`POST https://cdn.example.com/upload/01?secret-123`, `POST https://cdn.example.com/upload/01?[REDACTED]`},
			{`POST https://cdn.example/upload/01?otherSecret&foo=bar`, `POST https://cdn.example/upload/01?[REDACTED]&foo=bar`},
			{`api_key=secret-123`, `api_key=[REDACTED]`},
		}
		for _, tc := range cases {
			got := infrastructure.RedactAPIKey(tc.in, "secret-123")
			if got != tc.want {
				t.Errorf("RedactAPIKey(%q) = %q, want %q", tc.in, got, tc.want)
			}
		}

		cfgWithBare := doodstream.Config{
			APIKey:  testAPIKey,
			BaseURL: "https://cdn.example/upload/01?otherSecret&foo=bar",
		}
		if strings.Contains(cfgWithBare.String(), "otherSecret") || !strings.Contains(cfgWithBare.String(), "?[REDACTED]&foo=bar") {
			t.Errorf("Config.String() failed to redact bare query key with trailing &: %s", cfgWithBare.String())
		}
	})

	t.Run("NetworkError never leaks raw url.Error via Error or Unwrap", func(t *testing.T) {
		client, err := doodstream.NewClient(
			testAPIKey,
			doodstream.WithBaseURL("http://127.0.0.1:1/api"),
			doodstream.WithTimeout(200*time.Millisecond),
			doodstream.WithRetryPolicy(doodstream.RetryPolicy{MaxRetries: 0}),
		)
		if err != nil {
			t.Fatalf("NewClient failed: %v", err)
		}
		_, err = client.Account.GetInfo(context.Background())
		var netErr *doodstream.NetworkError
		if !errors.As(err, &netErr) {
			t.Fatalf("expected *NetworkError, got %T (%v)", err, err)
		}
		if strings.Contains(err.Error(), testAPIKey) {
			t.Errorf("NetworkError leaked API key: %s", err.Error())
		}
		if unwrapped := errors.Unwrap(err); unwrapped != nil && strings.Contains(unwrapped.Error(), testAPIKey) {
			t.Errorf("NetworkError.Unwrap() leaked API key: %s", unwrapped.Error())
		}
	})

	t.Run("ParseBoolResult redacts echoed API key in Error Message and BodySnippet", func(t *testing.T) {
		ctx := context.Background()
		client, _ := newMockClient(t, func(w http.ResponseWriter, r *http.Request) {
			_, _ = w.Write([]byte(`{"msg":"OK","status":200,"result":"bad-bool-` + testAPIKey + `"}`))
		})

		calls := []struct {
			name string
			fn   func() error
		}{
			{"folder/rename", func() error { _, err := client.Folders.Rename(ctx, "123", "n"); return err }},
			{"file/rename", func() error { _, err := client.Files.Rename(ctx, "xxx", "t"); return err }},
			{"file/move", func() error { _, err := client.Files.Move(ctx, "xxx", "0"); return err }},
		}

		for _, tc := range calls {
			err := tc.fn()
			var apiErr *doodstream.APIError
			if !errors.As(err, &apiErr) {
				t.Fatalf("%s: expected *APIError, got %T (%v)", tc.name, err, err)
			}
			if strings.Contains(err.Error(), testAPIKey) {
				t.Errorf("%s: err.Error() leaked API key: %q", tc.name, err.Error())
			}
			if strings.Contains(apiErr.Message, testAPIKey) {
				t.Errorf("%s: apiErr.Message leaked API key: %q", tc.name, apiErr.Message)
			}
			if strings.Contains(apiErr.BodySnippet, testAPIKey) {
				t.Errorf("%s: apiErr.BodySnippet leaked API key: %q", tc.name, apiErr.BodySnippet)
			}
		}
	})
}

func TestParseRetryAfterOverflowBoundary(t *testing.T) {
	now := time.Unix(1_700_000_000, 0)
	maxSecs := float64(math.MaxInt64) / float64(time.Second)
	exactMax := strconv.FormatFloat(maxSecs, 'f', -1, 64)

	if got := infrastructure.ParseRetryAfter(exactMax, now); got != nil {
		t.Errorf("ParseRetryAfter(%q) = %v, want nil (overflow boundary)", exactMax, *got)
	}
	if got := infrastructure.ParseRetryAfter("1e12", now); got != nil {
		t.Errorf("ParseRetryAfter(1e12) = %v, want nil", *got)
	}
	if got := infrastructure.ParseRetryAfter("2.5", now); got == nil || *got != 2500*time.Millisecond {
		t.Errorf("ParseRetryAfter(2.5) = %v, want 2.5s", got)
	}
}
