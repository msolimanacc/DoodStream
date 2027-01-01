package infrastructure

import (
	"context"
	"fmt"
	"io"
	"math"
	"mime/multipart"
	"net/http"
	"net/textproto"
	"net/url"
	"path/filepath"
	"sort"
	"strconv"
	"strings"
	"time"

	"github.com/msolimanacc/DoodStream/sdks/go/domain"
)

// ParseRetryAfter parses an HTTP Retry-After header expressed as delta-seconds
// (with NaN/Inf/overflow guards) or an HTTP-date relative to now.
func ParseRetryAfter(header string, now time.Time) *time.Duration {
	trimmed := strings.TrimSpace(header)
	if trimmed == "" {
		return nil
	}
	if secs, err := strconv.ParseFloat(trimmed, 64); err == nil {
		if math.IsNaN(secs) || math.IsInf(secs, 0) {
			return nil
		}
		if secs < 0 {
			zero := time.Duration(0)
			return &zero
		}
		maxSecs := float64(math.MaxInt64) / float64(time.Second)
		if secs >= maxSecs {
			return nil
		}
		d := time.Duration(secs * float64(time.Second))
		return &d
	}
	if t, err := http.ParseTime(trimmed); err == nil {
		d := t.Sub(now)
		if d < 0 {
			d = 0
		}
		return &d
	}
	return nil
}

// HTTPAdapter implements domain.HTTPTransport over stdlib net/http with
// streaming io.Pipe multipart uploads and API-key redaction.
type HTTPAdapter struct {
	cfg         domain.Config
	client      *http.Client
	rateLimiter domain.RateLimiter
	nowFn       func() time.Time
}

// NewHTTPAdapter constructs an HTTPAdapter using client (or a pooled default if nil).
func NewHTTPAdapter(cfg domain.Config, client *http.Client, limiter domain.RateLimiter) *HTTPAdapter {
	if client == nil {
		client = &http.Client{}
	}
	return &HTTPAdapter{
		cfg:         cfg,
		client:      client,
		rateLimiter: limiter,
		nowFn:       time.Now,
	}
}

func (a *HTTPAdapter) waitRateLimit(ctx context.Context) error {
	if a.rateLimiter == nil {
		return nil
	}
	if err := a.rateLimiter.Wait(ctx); err != nil {
		msg, isTimeout, safeCause := SanitizeTransportError(err, a.cfg.APIKey)
		return &domain.NetworkError{Message: msg, Timeout: isTimeout, Cause: safeCause}
	}
	return nil
}

// Get executes an authenticated GET request against cfg.BaseURL + path.
func (a *HTTPAdapter) Get(ctx context.Context, path string, query map[string]string, _ bool) (*domain.HTTPResponse, error) {
	if err := a.waitRateLimit(ctx); err != nil {
		return nil, err
	}

	reqCtx := ctx
	var cancel context.CancelFunc
	if a.cfg.Timeout > 0 {
		reqCtx, cancel = context.WithTimeout(ctx, a.cfg.Timeout)
		defer cancel()
	}

	base := strings.TrimRight(a.cfg.BaseURL, "/")
	rel := strings.TrimLeft(path, "/")
	fullURL := base + "/" + rel

	parsed, err := url.Parse(fullURL)
	if err != nil {
		msg, isTimeout, safeCause := SanitizeTransportError(err, a.cfg.APIKey)
		return nil, &domain.NetworkError{Message: msg, Timeout: isTimeout, Cause: safeCause}
	}

	values := parsed.Query()
	for k, v := range query {
		values.Set(k, v)
	}
	values.Set("key", a.cfg.APIKey)
	parsed.RawQuery = values.Encode()

	req, err := http.NewRequestWithContext(reqCtx, http.MethodGet, parsed.String(), nil)
	if err != nil {
		msg, isTimeout, safeCause := SanitizeTransportError(err, a.cfg.APIKey)
		return nil, &domain.NetworkError{Message: msg, Timeout: isTimeout, Cause: safeCause}
	}
	if a.cfg.UserAgent != "" {
		req.Header.Set("User-Agent", a.cfg.UserAgent)
	}
	req.Header.Set("Accept", "application/json")

	resp, err := a.client.Do(req)
	if err != nil {
		msg, isTimeout, safeCause := SanitizeTransportError(err, a.cfg.APIKey)
		return nil, &domain.NetworkError{Message: msg, Timeout: isTimeout, Cause: safeCause}
	}
	defer resp.Body.Close()

	body, err := io.ReadAll(resp.Body)
	if err != nil {
		msg, isTimeout, safeCause := SanitizeTransportError(err, a.cfg.APIKey)
		return nil, &domain.NetworkError{Message: msg, Timeout: isTimeout, Cause: safeCause}
	}

	return &domain.HTTPResponse{
		StatusCode:  resp.StatusCode,
		Body:        body,
		RetryAfter:  ParseRetryAfter(resp.Header.Get("Retry-After"), a.nowFn()),
		ContentType: resp.Header.Get("Content-Type"),
	}, nil
}

// PostMultipart streams a multipart/form-data upload to absoluteURL?{api_key}
// using io.Pipe so video files are never buffered in RAM.
func (a *HTTPAdapter) PostMultipart(ctx context.Context, absoluteURL string, fields map[string]string, filePart domain.MultipartFilePart) (*domain.HTTPResponse, error) {
	if err := a.waitRateLimit(ctx); err != nil {
		return nil, err
	}

	parsed, err := url.Parse(strings.TrimSpace(absoluteURL))
	if err != nil || (parsed.Scheme != "http" && parsed.Scheme != "https") || parsed.Host == "" {
		return nil, &domain.ValidationError{Param: "uploadServerURL", Message: "upload server URL must be an absolute http/https URL"}
	}
	escapedKey := url.QueryEscape(a.cfg.APIKey)
	if parsed.RawQuery == "" {
		parsed.RawQuery = escapedKey
	} else {
		parsed.RawQuery = parsed.RawQuery + "&" + escapedKey
	}

	reqCtx := ctx
	var cancel context.CancelFunc
	if a.cfg.UploadTimeout > 0 {
		reqCtx, cancel = context.WithTimeout(ctx, a.cfg.UploadTimeout)
		defer cancel()
	}

	pr, pw := io.Pipe()
	mw := multipart.NewWriter(pw)
	// Read the generated random boundary synchronously before starting the goroutine.
	contentType := mw.FormDataContentType()

	// Unblock both net/http's writeLoop (reading pr) and the multipart writer (writing pw)
	// immediately if reqCtx is canceled or times out — even when the caller's io.Reader is stalled.
	stopPipe := context.AfterFunc(reqCtx, func() {
		err := reqCtx.Err()
		_ = pw.CloseWithError(err)
		_ = pr.CloseWithError(err)
	})
	defer stopPipe()

	errCh := make(chan error, 1)
	go func() {
		defer close(errCh)
		if err := writeMultipartBody(mw, fields, filePart); err != nil {
			_ = pw.CloseWithError(err)
			errCh <- err
			return
		}
		if err := mw.Close(); err != nil {
			_ = pw.CloseWithError(err)
			errCh <- err
			return
		}
		_ = pw.Close()
	}()

	req, err := http.NewRequestWithContext(reqCtx, http.MethodPost, parsed.String(), pr)
	if err != nil {
		_ = pw.CloseWithError(err)
		_ = pr.Close()
		waitMultipartDone(errCh)
		msg, isTimeout, safeCause := SanitizeTransportError(err, a.cfg.APIKey)
		return nil, &domain.NetworkError{Message: msg, Timeout: isTimeout, Cause: safeCause}
	}
	req.Header.Set("Content-Type", contentType)
	if a.cfg.UserAgent != "" {
		req.Header.Set("User-Agent", a.cfg.UserAgent)
	}
	req.Header.Set("Accept", "application/json")

	resp, doErr := a.client.Do(req)
	// Always close both pipe ends after client.Do returns so early HTTP rejections
	// (e.g. 429/502) and context cancellations unblock the writer goroutine immediately.
	_ = pr.Close()
	_ = pw.Close()

	if doErr != nil {
		waitMultipartDone(errCh)
		msg, isTimeout, safeCause := SanitizeTransportError(doErr, a.cfg.APIKey)
		return nil, &domain.NetworkError{Message: msg, Timeout: isTimeout, Cause: safeCause}
	}
	defer resp.Body.Close()

	body, readErr := io.ReadAll(resp.Body)
	waitMultipartDone(errCh)
	if readErr != nil {
		msg, isTimeout, safeCause := SanitizeTransportError(readErr, a.cfg.APIKey)
		return nil, &domain.NetworkError{Message: msg, Timeout: isTimeout, Cause: safeCause}
	}

	return &domain.HTTPResponse{
		StatusCode:  resp.StatusCode,
		Body:        body,
		RetryAfter:  ParseRetryAfter(resp.Header.Get("Retry-After"), a.nowFn()),
		ContentType: resp.Header.Get("Content-Type"),
	}, nil
}

// waitMultipartDone waits for the multipart writer goroutine to exit normally,
// bounding the wait so a caller-supplied io.Reader stalled in Read() cannot
// deadlock PostMultipart after the HTTP exchange has already completed/canceled.
func waitMultipartDone(errCh <-chan error) {
	t := time.NewTimer(50 * time.Millisecond)
	defer t.Stop()
	select {
	case <-errCh:
	case <-t.C:
	}
}

var quoteEscaper = strings.NewReplacer(`\`, `\\`, `"`, `\"`, "\r", "", "\n", "")

func writeMultipartBody(mw *multipart.Writer, fields map[string]string, filePart domain.MultipartFilePart) error {
	keys := make([]string, 0, len(fields))
	for k := range fields {
		keys = append(keys, k)
	}
	sort.Strings(keys)
	for _, k := range keys {
		if err := mw.WriteField(k, fields[k]); err != nil {
			return err
		}
	}

	var src io.Reader
	if filePart.Open != nil {
		rc, err := filePart.Open()
		if err != nil {
			return err
		}
		defer rc.Close()
		src = rc
	} else {
		src = filePart.Reader
	}
	if src == nil {
		return fmt.Errorf("multipart file reader is nil")
	}

	fieldName := filePart.FieldName
	if fieldName == "" {
		fieldName = "file"
	}
	fileName := filepath.Base(filePart.FileName)
	if fileName == "" || fileName == "." {
		fileName = "upload.bin"
	}

	var partWriter io.Writer
	var err error
	if filePart.ContentType != "" {
		h := make(textproto.MIMEHeader)
		h.Set("Content-Disposition", fmt.Sprintf(`form-data; name="%s"; filename="%s"`, quoteEscaper.Replace(fieldName), quoteEscaper.Replace(fileName)))
		h.Set("Content-Type", filePart.ContentType)
		partWriter, err = mw.CreatePart(h)
	} else {
		partWriter, err = mw.CreateFormFile(fieldName, fileName)
	}
	if err != nil {
		return err
	}

	_, err = io.Copy(partWriter, src)
	return err
}
