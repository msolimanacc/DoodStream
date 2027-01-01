package doodstream_test

import (
	"context"
	"errors"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync/atomic"
	"testing"

	doodstream "github.com/msolimanacc/DoodStream/sdks/go"
)

func TestExtrasBuildersZeroNetwork(t *testing.T) {
	var hits atomic.Int32
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		hits.Add(1)
	}))
	defer srv.Close()

	client, err := doodstream.NewClient(
		testAPIKey,
		doodstream.WithBaseURL(srv.URL+"/api"),
		doodstream.WithEmbedBaseURL("https://dood.so/"),
	)
	if err != nil {
		t.Fatalf("NewClient failed: %v", err)
	}

	t.Run("normalizes bare code, relative path, mirror URL, and protocol-relative URL", func(t *testing.T) {
		inputs := []string{
			"abc123",
			"/e/abc123",
			"https://dood.re/e/abc123",
			"https://dood.so/e/abc123?old=1",
			"//dood.to/e/abc123",
		}
		for _, in := range inputs {
			got, err := client.Extras.BuildRemoteSplashURL(in, "https://img.example.com/poster.jpg")
			if err != nil {
				t.Errorf("input %q unexpected error: %v", in, err)
				continue
			}
			wantPrefix := "https://dood.so/e/abc123?c_poster="
			if !strings.HasPrefix(got, wantPrefix) {
				t.Errorf("input %q got %q, want prefix %q", in, got, wantPrefix)
			}
		}
	})

	t.Run("subtitles and subtitle JSON", func(t *testing.T) {
		got, err := client.Extras.BuildRemoteSubtitlesURL("abc123", []doodstream.SubtitleTrack{
			{FileURL: "https://subs.example.com/en.srt", Label: "English"},
			{FileURL: "https://subs.example.com/ar.vtt", Label: "Arabic"},
		})
		if err != nil {
			t.Fatalf("unexpected error: %v", err)
		}
		if !strings.HasPrefix(got, "https://dood.so/e/abc123?") ||
			!strings.Contains(got, "c1_file=") ||
			!strings.Contains(got, "c1_label=English") ||
			!strings.Contains(got, "c2_file=") ||
			!strings.Contains(got, "c2_label=Arabic") {
			t.Errorf("unexpected subtitles URL: %s", got)
		}

		gotJSON, err := client.Extras.BuildRemoteSubtitleJSONURL("/e/abc123", "https://subs.example.com/tracks.json")
		if err != nil {
			t.Fatalf("unexpected error: %v", err)
		}
		if !strings.HasPrefix(gotJSON, "https://dood.so/e/abc123?subtitle_json=") {
			t.Errorf("unexpected subtitle_json URL: %s", gotJSON)
		}
	})

	t.Run("BuildEmbedURL composable and rejects simultaneous subtitles and subtitle_json", func(t *testing.T) {
		got, err := client.Extras.BuildEmbedURL("https://dood.re/e/abc123", doodstream.EmbedURLOptions{
			PosterURL: "https://img.example.com/p.jpg",
			Subtitles: []doodstream.SubtitleTrack{{FileURL: "https://s.example.com/en.vtt", Label: "EN"}},
		})
		if err != nil {
			t.Fatalf("unexpected error: %v", err)
		}
		if !strings.Contains(got, "c_poster=") || !strings.Contains(got, "c1_file=") {
			t.Errorf("unexpected embed URL: %s", got)
		}

		_, err = client.Extras.BuildEmbedURL("abc123", doodstream.EmbedURLOptions{
			Subtitles:       []doodstream.SubtitleTrack{{FileURL: "https://s.example.com/en.vtt", Label: "EN"}},
			SubtitleJSONURL: "https://s.example.com/tracks.json",
		})
		var valErr *doodstream.ValidationError
		if !errors.As(err, &valErr) {
			t.Fatalf("expected *ValidationError for simultaneous subtitles + subtitleJSONURL, got %T (%v)", err, err)
		}
	})

	t.Run("rejects extra path segments and internal whitespace", func(t *testing.T) {
		invalidInputs := []string{
			"",
			"   ",
			"https://dood.re/d/abc123",
			"https://dood.re/e/abc/extra",
			"/e/abc/extra",
			"abc/def",
			"abc def",
			"abc\tdef",
		}
		for _, bad := range invalidInputs {
			_, err := client.Extras.BuildRemoteSplashURL(bad, "https://img.example.com/p.jpg")
			var valErr *doodstream.ValidationError
			if !errors.As(err, &valErr) {
				t.Errorf("input %q: expected *ValidationError, got %T (%v)", bad, err, err)
			}
		}
	})

	if hits.Load() != 0 {
		t.Errorf("ExtrasService must make ZERO network requests, got %d", hits.Load())
	}
}

func TestBoundaryValidationBeforeNetwork(t *testing.T) {
	var hits atomic.Int32
	client, _ := newMockClient(t, func(w http.ResponseWriter, r *http.Request) {
		hits.Add(1)
	})
	ctx := context.Background()

	assertValidationErr := func(name string, err error) {
		t.Helper()
		var valErr *doodstream.ValidationError
		if !errors.As(err, &valErr) {
			t.Errorf("%s: expected *ValidationError, got %T (%v)", name, err, err)
		}
	}

	if _, err := doodstream.NewClient(""); err == nil {
		t.Errorf("expected error for empty API key")
	}

	badPerPage := 201
	zeroPerPage := 0
	negMins := -1
	posMins := 5
	_, err := client.Files.List(ctx, &doodstream.FileListOptions{PerPage: &badPerPage})
	assertValidationErr("per_page 201", err)
	_, err = client.Files.List(ctx, &doodstream.FileListOptions{PerPage: &zeroPerPage})
	assertValidationErr("per_page 0", err)
	_, err = client.Files.List(ctx, &doodstream.FileListOptions{CreatedMinutesAgo: &negMins})
	assertValidationErr("negative created minutes", err)
	_, err = client.Files.List(ctx, &doodstream.FileListOptions{CreatedTimestamp: "   "})
	assertValidationErr("whitespace created timestamp", err)
	_, err = client.Files.List(ctx, &doodstream.FileListOptions{CreatedTimestamp: "2026-02-30 12:00:00"})
	assertValidationErr("invalid calendar created timestamp", err)
	_, err = client.Files.List(ctx, &doodstream.FileListOptions{CreatedTimestamp: "yesterday"})
	assertValidationErr("non-format created timestamp", err)
	_, err = client.Files.List(ctx, &doodstream.FileListOptions{CreatedTimestamp: "2026-05-01 12:00:00", CreatedMinutesAgo: &posMins})
	assertValidationErr("both created forms", err)

	_, err = client.Account.GetStats(ctx, &doodstream.AccountStatsOptions{FromDate: "2026-02-30"})
	assertValidationErr("invalid from_date", err)
	_, err = client.Account.GetStats(ctx, &doodstream.AccountStatsOptions{ToDate: "01-01-2026"})
	assertValidationErr("bad to_date format", err)

	_, err = client.Files.CheckStatus(ctx)
	assertValidationErr("empty file codes", err)
	_, err = client.Files.GetInfo(ctx, "ok", "   ")
	assertValidationErr("blank file code element", err)
	_, err = client.Files.Rename(ctx, "", "t")
	assertValidationErr("empty file rename code", err)
	_, err = client.Files.Move(ctx, "a", "")
	assertValidationErr("empty file move folder", err)
	_, err = client.Files.Search(ctx, "")
	assertValidationErr("empty search term", err)

	_, err = client.Folders.Create(ctx, "", "")
	assertValidationErr("empty folder name", err)
	_, err = client.Folders.Rename(ctx, "", "n")
	assertValidationErr("empty folder rename id", err)

	_, err = client.RemoteUpload.Add(ctx, "ftp://bad", nil)
	assertValidationErr("non-http remote URL", err)
	_, err = client.RemoteUpload.GetStatus(ctx, "")
	assertValidationErr("empty remote status code", err)
	_, err = client.RemoteUpload.PerformActions(ctx, doodstream.RemoteUploadActionOptions{})
	assertValidationErr("empty remote actions", err)

	_, err = client.Upload.UploadFileFromPath(ctx, "/nonexistent/path/video.mp4", "")
	assertValidationErr("missing file path", err)
	_, err = client.Upload.UploadFile(ctx, "", strings.NewReader("x"), "")
	assertValidationErr("empty upload filename", err)
	_, err = client.Upload.UploadFileReplayable(ctx, "a.mp4", nil, "")
	assertValidationErr("nil upload factory", err)
	_, err = client.Upload.CloneFile(ctx, "", "")
	assertValidationErr("empty clone code", err)

	if hits.Load() != 0 {
		t.Errorf("validation must fail BEFORE network I/O; got %d HTTP hits", hits.Load())
	}
}
