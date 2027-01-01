package doodstream_test

import (
	"bytes"
	"context"
	"errors"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	doodstream "github.com/msolimanacc/DoodStream/sdks/go"
)

func TestStreamingMultipartUploadAndFields(t *testing.T) {
	ctx := context.Background()
	payload := bytes.Repeat([]byte("chunk-data-0123456789abcdef"), 4096) // ~110KB

	var gotContentType string
	var gotAPIKeyField string
	var gotFolderID string
	var gotFileName string
	var gotFileBytes []byte
	var gotQuery string

	cdn := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		gotContentType = r.Header.Get("Content-Type")
		gotQuery = r.URL.RawQuery
		mr, err := r.MultipartReader()
		if err != nil {
			t.Errorf("MultipartReader failed: %v", err)
			w.WriteHeader(http.StatusBadRequest)
			return
		}
		for {
			part, err := mr.NextPart()
			if err == io.EOF {
				break
			}
			if err != nil {
				t.Errorf("NextPart failed: %v", err)
				return
			}
			data, _ := io.ReadAll(part)
			switch part.FormName() {
			case "api_key":
				gotAPIKeyField = string(data)
			case "fld_id":
				gotFolderID = string(data)
			case "file":
				gotFileName = part.FileName()
				gotFileBytes = data
			}
		}
		_, _ = w.Write(loadFixture(t, "upload_local_file.json"))
	}))
	defer cdn.Close()

	var serverFetches atomic.Int32
	api := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path == "/api/upload/server" {
			serverFetches.Add(1)
			_, _ = w.Write([]byte(`{"msg":"OK","status":200,"server_time":"2027-01-01 00:00:00","result":"` + cdn.URL + `/upload/01"}`))
			return
		}
		t.Errorf("unexpected API path: %s", r.URL.Path)
	}))
	defer api.Close()

	client, err := doodstream.NewClient(
		testAPIKey,
		doodstream.WithBaseURL(api.URL+"/api"),
	)
	if err != nil {
		t.Fatalf("NewClient failed: %v", err)
	}

	tmpDir := t.TempDir()
	videoPath := filepath.Join(tmpDir, "demo.mp4")
	if err := os.WriteFile(videoPath, payload, 0o600); err != nil {
		t.Fatalf("write temp file failed: %v", err)
	}

	uploaded, err := client.Upload.UploadFileFromPath(ctx, videoPath, "77")
	if err != nil {
		t.Fatalf("UploadFileFromPath failed: %v", err)
	}
	if len(uploaded) != 1 || uploaded[0].FileCode != "xxx" {
		t.Fatalf("unexpected uploaded result: %+v", uploaded)
	}
	if serverFetches.Load() != 1 {
		t.Errorf("expected 1 upload/server fetch, got %d", serverFetches.Load())
	}
	if gotQuery != testAPIKey || gotAPIKeyField != testAPIKey || gotFolderID != "77" || gotFileName != "demo.mp4" {
		t.Errorf("unexpected multipart metadata: query=%q api_key=%q fld_id=%q filename=%q", gotQuery, gotAPIKeyField, gotFolderID, gotFileName)
	}
	if !bytes.Equal(gotFileBytes, payload) {
		t.Errorf("uploaded bytes mismatch: got %d bytes, want %d", len(gotFileBytes), len(payload))
	}
	if !strings.HasPrefix(gotContentType, "multipart/form-data; boundary=") {
		t.Errorf("missing dynamic multipart boundary in Content-Type: %q", gotContentType)
	}
}

func TestUploadRetryReplayabilityMatrix(t *testing.T) {
	ctx := context.Background()

	t.Run("non-seekable io.Reader NEVER retries on 429", func(t *testing.T) {
		var postAttempts atomic.Int32
		cdn := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			postAttempts.Add(1)
			_, _ = io.Copy(io.Discard, r.Body)
			w.WriteHeader(http.StatusTooManyRequests)
			_, _ = w.Write(loadFixture(t, "error_rate_limit_429_string_status.json"))
		}))
		defer cdn.Close()

		api := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			_, _ = w.Write([]byte(`{"msg":"OK","status":200,"result":"` + cdn.URL + `/upload/01"}`))
		}))
		defer api.Close()

		client, _ := doodstream.NewClient(
			testAPIKey,
			doodstream.WithBaseURL(api.URL+"/api"),
			doodstream.WithRetryPolicy(doodstream.RetryPolicy{MaxRetries: 3, BaseDelay: time.Millisecond}),
			doodstream.WithSleeper(func(ctx context.Context, d time.Duration) error { return nil }),
		)
		pr, pw := io.Pipe()
		go func() {
			_, _ = pw.Write([]byte("streaming-non-seekable"))
			_ = pw.Close()
		}()
		_, err := client.Upload.UploadFile(ctx, "stream.mp4", pr, "")
		var rlErr *doodstream.RateLimitError
		if !errors.As(err, &rlErr) {
			t.Fatalf("expected *RateLimitError, got %T (%v)", err, err)
		}
		if postAttempts.Load() != 1 {
			t.Errorf("non-seekable io.Reader must NOT retry on 429; got %d attempts", postAttempts.Load())
		}
	})

	t.Run("replayable factory retries on 429 reusing same uploadServerUrl", func(t *testing.T) {
		var serverFetches atomic.Int32
		var postAttempts atomic.Int32
		var opens atomic.Int32

		cdn := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			n := postAttempts.Add(1)
			_, _ = io.Copy(io.Discard, r.Body)
			if n == 1 {
				w.WriteHeader(http.StatusTooManyRequests)
				_, _ = w.Write(loadFixture(t, "error_rate_limit_429_string_status.json"))
				return
			}
			_, _ = w.Write(loadFixture(t, "upload_local_file.json"))
		}))
		defer cdn.Close()

		api := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			serverFetches.Add(1)
			_, _ = w.Write([]byte(`{"msg":"OK","status":200,"result":"` + cdn.URL + `/upload/01"}`))
		}))
		defer api.Close()

		client, _ := doodstream.NewClient(
			testAPIKey,
			doodstream.WithBaseURL(api.URL+"/api"),
			doodstream.WithRetryPolicy(doodstream.RetryPolicy{MaxRetries: 3, BaseDelay: time.Millisecond}),
			doodstream.WithSleeper(func(ctx context.Context, d time.Duration) error { return nil }),
		)

		uploaded, err := client.Upload.UploadFileReplayable(ctx, "replay.mp4", func() (io.ReadCloser, error) {
			opens.Add(1)
			return io.NopCloser(strings.NewReader("replayable-bytes")), nil
		}, "12")
		if err != nil {
			t.Fatalf("UploadFileReplayable failed: %v", err)
		}
		if len(uploaded) != 1 || uploaded[0].FileCode != "xxx" {
			t.Fatalf("unexpected uploaded: %+v", uploaded)
		}
		if serverFetches.Load() != 1 {
			t.Errorf("expected uploadServerUrl to be fetched once and reused, got %d", serverFetches.Load())
		}
		if postAttempts.Load() != 2 || opens.Load() != 2 {
			t.Errorf("expected 2 POST attempts and 2 factory opens, got %d and %d", postAttempts.Load(), opens.Load())
		}
	})

	t.Run("replayable factory NEVER retries POST on 503", func(t *testing.T) {
		var postAttempts atomic.Int32
		cdn := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			postAttempts.Add(1)
			_, _ = io.Copy(io.Discard, r.Body)
			w.WriteHeader(http.StatusServiceUnavailable)
			_, _ = w.Write([]byte(`{"msg":"Unavailable","status":503}`))
		}))
		defer cdn.Close()

		client, _ := doodstream.NewClient(
			testAPIKey,
			doodstream.WithBaseURL("http://127.0.0.1:1/api"),
			doodstream.WithRetryPolicy(doodstream.RetryPolicy{MaxRetries: 3, BaseDelay: time.Millisecond}),
			doodstream.WithSleeper(func(ctx context.Context, d time.Duration) error { return nil }),
		)
		_, err := client.Upload.UploadToServerReplayable(ctx, cdn.URL+"/upload/01", "a.mp4", func() (io.ReadCloser, error) {
			return io.NopCloser(strings.NewReader("bytes")), nil
		}, "")
		if err == nil {
			t.Fatal("expected error on 503")
		}
		if postAttempts.Load() != 1 {
			t.Errorf("POST upload must NEVER retry on 503; got %d attempts", postAttempts.Load())
		}
	})
}

func TestUploadEarlyRejectionAndCancellationNoLeak(t *testing.T) {
	baseGoroutines := runtime.NumGoroutine()

	t.Run("early HTTP 429 before reading body", func(t *testing.T) {
		cdn := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			// Intentionally do NOT drain r.Body!
			w.WriteHeader(http.StatusTooManyRequests)
			_, _ = w.Write(loadFixture(t, "error_rate_limit_429_string_status.json"))
		}))
		defer cdn.Close()

		client, _ := doodstream.NewClient(
			testAPIKey,
			doodstream.WithBaseURL("http://127.0.0.1:1/api"),
			doodstream.WithRetryPolicy(doodstream.RetryPolicy{MaxRetries: 0}),
		)
		largeStream := bytes.NewReader(bytes.Repeat([]byte("A"), 2*1024*1024))
		_, err := client.Upload.UploadToServer(context.Background(), cdn.URL+"/upload/01", "big.mp4", largeStream, "")
		var rlErr *doodstream.RateLimitError
		if !errors.As(err, &rlErr) {
			t.Fatalf("expected *RateLimitError, got %T (%v)", err, err)
		}
	})

	t.Run("context cancellation during slow stream does not deadlock", func(t *testing.T) {
		handlerDone := make(chan struct{})
		cdn := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			select {
			case <-r.Context().Done():
			case <-handlerDone:
			}
		}))
		defer func() {
			close(handlerDone)
			cdn.Close()
		}()

		client, _ := doodstream.NewClient(
			testAPIKey,
			doodstream.WithBaseURL("http://127.0.0.1:1/api"),
			doodstream.WithRetryPolicy(doodstream.RetryPolicy{MaxRetries: 0}),
		)
		ctx, cancel := context.WithTimeout(context.Background(), 100*time.Millisecond)
		defer cancel()

		pr, pw := io.Pipe()
		defer pw.Close()

		_, err := client.Upload.UploadToServer(ctx, cdn.URL+"/upload/01", "slow.mp4", pr, "")
		var netErr *doodstream.NetworkError
		if !errors.As(err, &netErr) {
			t.Fatalf("expected *NetworkError on cancel, got %T (%v)", err, err)
		}
	})

	time.Sleep(50 * time.Millisecond)
	after := runtime.NumGoroutine()
	if after > baseGoroutines+4 {
		t.Errorf("possible goroutine leak: before=%d after=%d", baseGoroutines, after)
	}
}
