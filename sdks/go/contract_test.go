package doodstream_test

import (
	"context"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"

	doodstream "github.com/msolimanacc/DoodStream/sdks/go"
)

const testAPIKey = "test-secret-api-key-98765"

func loadFixture(t *testing.T, name string) []byte {
	t.Helper()
	path := filepath.Join("..", "..", "spec", "fixtures", name)
	data, err := os.ReadFile(path)
	if err != nil {
		t.Fatalf("failed to read fixture %s: %v", name, err)
	}
	return data
}

func newMockClient(t *testing.T, handler http.HandlerFunc) (*doodstream.Client, *httptest.Server) {
	t.Helper()
	srv := httptest.NewServer(handler)
	t.Cleanup(srv.Close)

	client, err := doodstream.NewClient(
		testAPIKey,
		doodstream.WithBaseURL(srv.URL+"/api/"),
		doodstream.WithEmbedBaseURL("https://dood.so/"),
		doodstream.WithRetryPolicy(doodstream.RetryPolicy{MaxRetries: 0}),
	)
	if err != nil {
		t.Fatalf("NewClient failed: %v", err)
	}
	return client, srv
}

func TestManifestFixturesExistAndCovered(t *testing.T) {
	manifestBytes := loadFixture(t, "manifest.json")
	var manifest struct {
		Fixtures []struct {
			File string `json:"file"`
		} `json:"fixtures"`
	}
	if err := json.Unmarshal(manifestBytes, &manifest); err != nil {
		t.Fatalf("invalid manifest.json: %v", err)
	}
	if len(manifest.Fixtures) != 33 {
		t.Fatalf("expected 33 fixtures in manifest.json, got %d", len(manifest.Fixtures))
	}

	covered := map[string]bool{
		"account_info.json": true,
		"account_info_premium_typo_and_string_storage.json": true,
		"account_info_unlimited_storage.json":               true,
		"account_stats.json":                                true,
		"account_stats_empty_object.json":                   true,
		"dmca_list.json":                                    true,
		"upload_server.json":                                true,
		"upload_local_file.json":                            true,
		"file_clone.json":                                   true,
		"remote_upload_add.json":                            true,
		"remote_upload_list.json":                           true,
		"remote_upload_status.json":                         true,
		"remote_upload_slots.json":                          true,
		"remote_upload_actions.json":                        true,
		"folder_create.json":                                true,
		"folder_rename.json":                                true,
		"folder_rename_string_true.json":                    true,
		"folder_list.json":                                  true,
		"folder_list_only_folders_missing_files.json":       true,
		"file_list.json":                                    true,
		"file_list_public_field.json":                       true,
		"file_check.json":                                   true,
		"file_info.json":                                    true,
		"file_image.json":                                   true,
		"file_rename.json":                                  true,
		"file_move.json":                                    true,
		"search_videos.json":                                true,
		"search_videos_live_array.json":                     true,
		"search_videos_doc_string_true.json":                true,
		"error_rate_limit_429_string_status.json":           true,
		"error_invalid_key_403.json":                        true,
		"error_not_found_404.json":                          true,
		"upload_cdn_html_error.txt":                         true,
	}
	for _, f := range manifest.Fixtures {
		if !covered[f.File] {
			t.Errorf("fixture %q not listed in contract test coverage", f.File)
		}
	}
}

func TestAccountEndpointsAndQuirks(t *testing.T) {
	ctx := context.Background()

	t.Run("GetInfo happy", func(t *testing.T) {
		client, _ := newMockClient(t, func(w http.ResponseWriter, r *http.Request) {
			if r.URL.Path != "/api/account/info" {
				t.Errorf("unexpected path: %s", r.URL.Path)
			}
			if r.URL.Query().Get("key") != testAPIKey {
				t.Errorf("missing/wrong key query param")
			}
			w.Header().Set("Content-Type", "application/json")
			_, _ = w.Write(loadFixture(t, "account_info.json"))
		})
		info, err := client.Account.GetInfo(ctx)
		if err != nil {
			t.Fatalf("unexpected error: %v", err)
		}
		if info.Email != "email@test.com" || info.Balance != "0.00000" {
			t.Errorf("unexpected info: %+v", info)
		}
		if info.StorageUsed != 24186265 {
			t.Errorf("expected StorageUsed=24186265, got %d", info.StorageUsed)
		}
		if info.StorageLeft == nil || *info.StorageLeft != 128824832615 || info.IsStorageUnlimited {
			t.Errorf("unexpected StorageLeft: %v (unlimited=%v)", info.StorageLeft, info.IsStorageUnlimited)
		}
		if info.PremiumExpire == nil || *info.PremiumExpire != "2025-10-24 21:00:00" {
			t.Errorf("unexpected PremiumExpire: %v", info.PremiumExpire)
		}
	})

	t.Run("GetInfo premim_expire typo and string storage_left", func(t *testing.T) {
		client, _ := newMockClient(t, func(w http.ResponseWriter, r *http.Request) {
			_, _ = w.Write(loadFixture(t, "account_info_premium_typo_and_string_storage.json"))
		})
		info, err := client.Account.GetInfo(ctx)
		if err != nil {
			t.Fatalf("unexpected error: %v", err)
		}
		if info.StorageLeft == nil || *info.StorageLeft != 128824832615 || info.IsStorageUnlimited {
			t.Errorf("unexpected storage: %+v", info)
		}
		if info.PremiumExpire == nil || *info.PremiumExpire != "2025-10-24 21:00:00" {
			t.Errorf("unexpected PremiumExpire: %v", info.PremiumExpire)
		}
	})

	t.Run("GetInfo unlimited storage", func(t *testing.T) {
		client, _ := newMockClient(t, func(w http.ResponseWriter, r *http.Request) {
			_, _ = w.Write(loadFixture(t, "account_info_unlimited_storage.json"))
		})
		info, err := client.Account.GetInfo(ctx)
		if err != nil {
			t.Fatalf("unexpected error: %v", err)
		}
		if info.StorageLeft != nil || !info.IsStorageUnlimited {
			t.Errorf("expected nil StorageLeft and unlimited=true, got %+v", info)
		}
		if info.Balance != "12.50000" {
			t.Errorf("expected exact decimal balance 12.50000, got %q", info.Balance)
		}
	})

	t.Run("GetInfo empty premim_expire falls back to premium_expire", func(t *testing.T) {
		client, _ := newMockClient(t, func(w http.ResponseWriter, r *http.Request) {
			_, _ = w.Write([]byte(`{"msg":"OK","status":200,"server_time":"2027-01-01 00:00:00","result":{"email":"a@b.com","balance":"1.00","storage_used":"10","storage_left":20,"premim_expire":"","premium_expire":"2028-01-01 00:00:00"}}`))
		})
		info, err := client.Account.GetInfo(ctx)
		if err != nil {
			t.Fatalf("unexpected error: %v", err)
		}
		if info.PremiumExpire == nil || *info.PremiumExpire != "2028-01-01 00:00:00" {
			t.Errorf("expected fallback premium_expire, got %v", info.PremiumExpire)
		}
	})

	t.Run("GetStats happy with query params", func(t *testing.T) {
		last := 7
		client, _ := newMockClient(t, func(w http.ResponseWriter, r *http.Request) {
			if r.URL.Path != "/api/account/stats" {
				t.Errorf("unexpected path: %s", r.URL.Path)
			}
			q := r.URL.Query()
			if q.Get("last") != "7" || q.Get("from_date") != "2017-08-11" || q.Get("to_date") != "2017-08-12" {
				t.Errorf("unexpected query: %s", r.URL.RawQuery)
			}
			_, _ = w.Write(loadFixture(t, "account_stats.json"))
		})
		stats, err := client.Account.GetStats(ctx, &doodstream.AccountStatsOptions{
			Last:     &last,
			FromDate: "2017-08-11",
			ToDate:   "2017-08-12",
		})
		if err != nil {
			t.Fatalf("unexpected error: %v", err)
		}
		if len(stats) != 2 || stats[0].Day != "2017-08-11" || stats[1].ProfitTotal != "0.00000" {
			t.Errorf("unexpected stats: %+v", stats)
		}
	})

	t.Run("GetStats empty object quirk", func(t *testing.T) {
		client, _ := newMockClient(t, func(w http.ResponseWriter, r *http.Request) {
			_, _ = w.Write(loadFixture(t, "account_stats_empty_object.json"))
		})
		stats, err := client.Account.GetStats(ctx, nil)
		if err != nil {
			t.Fatalf("unexpected error: %v", err)
		}
		if stats == nil || len(stats) != 0 {
			t.Errorf("expected non-nil empty slice, got %#v", stats)
		}
	})

	t.Run("ListDmca", func(t *testing.T) {
		perPage := 100
		page := 2
		client, _ := newMockClient(t, func(w http.ResponseWriter, r *http.Request) {
			if r.URL.Path != "/api/dmca/list" {
				t.Errorf("unexpected path: %s", r.URL.Path)
			}
			if r.URL.Query().Get("per_page") != "100" || r.URL.Query().Get("page") != "2" {
				t.Errorf("unexpected query: %s", r.URL.RawQuery)
			}
			_, _ = w.Write(loadFixture(t, "dmca_list.json"))
		})
		items, err := client.Account.ListDmca(ctx, &doodstream.DmcaListOptions{
			PerPage: &perPage,
			Page:    &page,
		})
		if err != nil {
			t.Fatalf("unexpected error: %v", err)
		}
		if len(items) != 1 || items[0].FileCode != "xxx" || items[0].FolderID != "0" || items[0].ProtectedDownload != "yyy" {
			t.Errorf("unexpected dmca items: %+v", items)
		}
	})
}

func TestUploadAndCloneEndpoints(t *testing.T) {
	ctx := context.Background()

	t.Run("GetUploadServer", func(t *testing.T) {
		client, _ := newMockClient(t, func(w http.ResponseWriter, r *http.Request) {
			if r.URL.Path != "/api/upload/server" {
				t.Errorf("unexpected path: %s", r.URL.Path)
			}
			_, _ = w.Write(loadFixture(t, "upload_server.json"))
		})
		srv, err := client.Upload.GetUploadServer(ctx)
		if err != nil {
			t.Fatalf("unexpected error: %v", err)
		}
		if srv.URL != "https://xxx.cloudatacdn.com/upload/01" {
			t.Errorf("unexpected upload server URL: %q", srv.URL)
		}
	})

	t.Run("UploadToServer happy", func(t *testing.T) {
		cdn := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			if r.Method != http.MethodPost {
				t.Errorf("expected POST, got %s", r.Method)
			}
			if r.URL.RawQuery != testAPIKey {
				t.Errorf("expected bare ?{api_key}, got %q", r.URL.RawQuery)
			}
			_, _ = io.Copy(io.Discard, r.Body)
			_, _ = w.Write(loadFixture(t, "upload_local_file.json"))
		}))
		defer cdn.Close()

		client, _ := newMockClient(t, func(w http.ResponseWriter, r *http.Request) {
			t.Errorf("unexpected API call: %s", r.URL.Path)
		})
		uploaded, err := client.Upload.UploadToServer(ctx, cdn.URL+"/upload/01", "clip.mp4", strings.NewReader("video-data"), "42")
		if err != nil {
			t.Fatalf("unexpected error: %v", err)
		}
		if len(uploaded) != 1 || uploaded[0].FileCode != "xxx" || !uploaded[0].CanPlay || uploaded[0].Size != 123456 || uploaded[0].ProtectedDownload != "https://dood.to/d/zzz" {
			t.Errorf("unexpected uploaded files: %+v", uploaded)
		}
	})

	t.Run("UploadToServer CDN HTML 502 error", func(t *testing.T) {
		cdn := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			w.Header().Set("Content-Type", "text/html")
			w.WriteHeader(http.StatusBadGateway)
			_, _ = w.Write(loadFixture(t, "upload_cdn_html_error.txt"))
		}))
		defer cdn.Close()

		client, _ := newMockClient(t, func(w http.ResponseWriter, r *http.Request) {})
		_, err := client.Upload.UploadToServer(ctx, cdn.URL+"/upload/01", "clip.mp4", strings.NewReader("data"), "")
		var apiErr *doodstream.APIError
		if !errors.As(err, &apiErr) {
			t.Fatalf("expected *APIError, got %T (%v)", err, err)
		}
		if apiErr.Status != 502 {
			t.Errorf("expected status 502, got %d", apiErr.Status)
		}
		if !strings.Contains(apiErr.BodySnippet, "502 Bad Gateway") {
			t.Errorf("expected HTML snippet in BodySnippet, got %q", apiErr.BodySnippet)
		}
	})

	t.Run("CloneFile", func(t *testing.T) {
		client, _ := newMockClient(t, func(w http.ResponseWriter, r *http.Request) {
			if r.URL.Path != "/api/file/clone" {
				t.Errorf("unexpected path: %s", r.URL.Path)
			}
			if r.URL.Query().Get("file_code") != "xxx" || r.URL.Query().Get("fld_id") != "9" {
				t.Errorf("unexpected query: %s", r.URL.RawQuery)
			}
			_, _ = w.Write(loadFixture(t, "file_clone.json"))
		})
		cloned, err := client.Upload.CloneFile(ctx, "xxx", "9")
		if err != nil {
			t.Fatalf("unexpected error: %v", err)
		}
		if cloned.FileCode != "xxx" || cloned.ProtectedDownload != "https://dood.la/d/yyy" || cloned.EmbedURL != "https://dood.la/e/xxx" {
			t.Errorf("unexpected cloned file: %+v", cloned)
		}
	})
}

func TestRemoteUploadEndpoints(t *testing.T) {
	ctx := context.Background()

	t.Run("Add", func(t *testing.T) {
		client, _ := newMockClient(t, func(w http.ResponseWriter, r *http.Request) {
			if r.URL.Path != "/api/upload/url" {
				t.Errorf("unexpected path: %s", r.URL.Path)
			}
			q := r.URL.Query()
			if q.Get("url") != "https://example.com/a b.mp4" || q.Get("fld_id") != "5" || q.Get("new_title") != "My Video" {
				t.Errorf("unexpected query: %s", r.URL.RawQuery)
			}
			_, _ = w.Write(loadFixture(t, "remote_upload_add.json"))
		})
		res, err := client.RemoteUpload.Add(ctx, "https://example.com/a b.mp4", &doodstream.AddRemoteUploadOptions{
			FolderID: "5",
			NewTitle: "My Video",
		})
		if err != nil {
			t.Fatalf("unexpected error: %v", err)
		}
		if res.FileCode != "98zukoh5jqiw" || res.TotalSlots != 100 || res.UsedSlots != 0 {
			t.Errorf("unexpected result: %+v", res)
		}
	})

	t.Run("List", func(t *testing.T) {
		client, _ := newMockClient(t, func(w http.ResponseWriter, r *http.Request) {
			if r.URL.Path != "/api/urlupload/list" {
				t.Errorf("unexpected path: %s", r.URL.Path)
			}
			_, _ = w.Write(loadFixture(t, "remote_upload_list.json"))
		})
		items, err := client.RemoteUpload.List(ctx)
		if err != nil {
			t.Fatalf("unexpected error: %v", err)
		}
		if len(items) != 1 || items[0].FileCode != "98zukoh5jqiw" || items[0].Status != "working" || items[0].FolderID != "0" {
			t.Errorf("unexpected items: %+v", items)
		}
	})

	t.Run("GetStatus", func(t *testing.T) {
		client, _ := newMockClient(t, func(w http.ResponseWriter, r *http.Request) {
			if r.URL.Path != "/api/urlupload/status" || r.URL.Query().Get("file_code") != "hjsnr087johj" {
				t.Errorf("unexpected request: %s?%s", r.URL.Path, r.URL.RawQuery)
			}
			_, _ = w.Write(loadFixture(t, "remote_upload_status.json"))
		})
		items, err := client.RemoteUpload.GetStatus(ctx, "hjsnr087johj")
		if err != nil {
			t.Fatalf("unexpected error: %v", err)
		}
		if len(items) != 1 || items[0].FileCode != "hjsnr087johj" {
			t.Errorf("unexpected status items: %+v", items)
		}
	})

	t.Run("GetSlots", func(t *testing.T) {
		client, _ := newMockClient(t, func(w http.ResponseWriter, r *http.Request) {
			if r.URL.Path != "/api/urlupload/slots" {
				t.Errorf("unexpected path: %s", r.URL.Path)
			}
			_, _ = w.Write(loadFixture(t, "remote_upload_slots.json"))
		})
		slots, err := client.RemoteUpload.GetSlots(ctx)
		if err != nil {
			t.Fatalf("unexpected error: %v", err)
		}
		if slots.TotalSlots != 100 || slots.UsedSlots != 10 {
			t.Errorf("unexpected slots: %+v", slots)
		}
	})

	t.Run("Actions and convenience helpers", func(t *testing.T) {
		var lastQuery string
		client, _ := newMockClient(t, func(w http.ResponseWriter, r *http.Request) {
			if r.URL.Path != "/api/urlupload/actions" {
				t.Errorf("unexpected path: %s", r.URL.Path)
			}
			lastQuery = r.URL.RawQuery
			_, _ = w.Write(loadFixture(t, "remote_upload_actions.json"))
		})

		res, err := client.RemoteUpload.RestartErrors(ctx)
		if err != nil {
			t.Fatalf("unexpected error: %v", err)
		}
		if res.Msg != "Errors restarted" || res.Status != 200 || res.ServerTime != "2017-08-11 04:30:07" {
			t.Errorf("unexpected action result: %+v", res)
		}
		if !strings.Contains(lastQuery, "restart_errors=1") {
			t.Errorf("expected restart_errors=1 in %q", lastQuery)
		}

		if _, err := client.RemoteUpload.ClearErrors(ctx); err != nil {
			t.Fatalf("ClearErrors failed: %v", err)
		}
		if !strings.Contains(lastQuery, "clear_errors=1") {
			t.Errorf("expected clear_errors=1 in %q", lastQuery)
		}

		if _, err := client.RemoteUpload.ClearAll(ctx); err != nil {
			t.Fatalf("ClearAll failed: %v", err)
		}
		if !strings.Contains(lastQuery, "clear_all=1") {
			t.Errorf("expected clear_all=1 in %q", lastQuery)
		}

		if _, err := client.RemoteUpload.DeleteTransfer(ctx, "abc123"); err != nil {
			t.Fatalf("DeleteTransfer failed: %v", err)
		}
		if !strings.Contains(lastQuery, "delete_code=abc123") {
			t.Errorf("expected delete_code=abc123 in %q", lastQuery)
		}
	})
}

func TestFolderEndpoints(t *testing.T) {
	ctx := context.Background()

	t.Run("Create", func(t *testing.T) {
		client, _ := newMockClient(t, func(w http.ResponseWriter, r *http.Request) {
			if r.URL.Path != "/api/folder/create" {
				t.Errorf("unexpected path: %s", r.URL.Path)
			}
			if r.URL.Query().Get("name") != "Movies" || r.URL.Query().Get("parent_id") != "1" {
				t.Errorf("unexpected query: %s", r.URL.RawQuery)
			}
			_, _ = w.Write(loadFixture(t, "folder_create.json"))
		})
		created, err := client.Folders.Create(ctx, "Movies", "1")
		if err != nil {
			t.Fatalf("unexpected error: %v", err)
		}
		if created.FolderID != "1234567" {
			t.Errorf("unexpected folder ID: %q", created.FolderID)
		}
	})

	t.Run("Rename bool and string true", func(t *testing.T) {
		for _, fx := range []string{"folder_rename.json", "folder_rename_string_true.json"} {
			client, _ := newMockClient(t, func(w http.ResponseWriter, r *http.Request) {
				if r.URL.Path != "/api/folder/rename" {
					t.Errorf("unexpected path: %s", r.URL.Path)
				}
				_, _ = w.Write(loadFixture(t, fx))
			})
			ok, err := client.Folders.Rename(ctx, "123", "New Name")
			if err != nil || !ok {
				t.Errorf("%s: expected true, nil; got %v, %v", fx, ok, err)
			}
		}
	})

	t.Run("List full and missing files", func(t *testing.T) {
		client, _ := newMockClient(t, func(w http.ResponseWriter, r *http.Request) {
			if r.URL.Path != "/api/folder/list" {
				t.Errorf("unexpected path: %s", r.URL.Path)
			}
			if r.URL.Query().Get("fld_id") != "0" {
				t.Errorf("expected default fld_id=0, got %q", r.URL.Query().Get("fld_id"))
			}
			_, _ = w.Write(loadFixture(t, "folder_list.json"))
		})
		contents, err := client.Folders.List(ctx, nil)
		if err != nil {
			t.Fatalf("unexpected error: %v", err)
		}
		if len(contents.Folders) != 1 || contents.Folders[0].FolderID != "123" {
			t.Errorf("unexpected folders: %+v", contents.Folders)
		}
		if len(contents.Files) != 1 || !contents.Files[0].IsPublic || !contents.Files[0].CanPlay || contents.Files[0].Length != 1234 {
			t.Errorf("unexpected files: %+v", contents.Files)
		}

		client2, _ := newMockClient(t, func(w http.ResponseWriter, r *http.Request) {
			if r.URL.Query().Get("only_folders") != "1" {
				t.Errorf("expected only_folders=1, got %q", r.URL.Query().Get("only_folders"))
			}
			_, _ = w.Write(loadFixture(t, "folder_list_only_folders_missing_files.json"))
		})
		contents2, err := client2.Folders.List(ctx, &doodstream.FolderListOptions{OnlyFolders: true})
		if err != nil {
			t.Fatalf("unexpected error: %v", err)
		}
		if contents2.Files == nil || len(contents2.Files) != 0 {
			t.Errorf("expected non-nil empty Files slice, got %#v", contents2.Files)
		}

		client3, _ := newMockClient(t, func(w http.ResponseWriter, r *http.Request) {
			_, _ = w.Write([]byte(`{"msg":"OK","status":200,"result":{"folders":null,"files":null}}`))
		})
		contents3, err := client3.Folders.List(ctx, nil)
		if err != nil {
			t.Fatalf("unexpected error: %v", err)
		}
		if contents3.Folders == nil || contents3.Files == nil {
			t.Errorf("expected non-nil slices for null folders/files: %#v", contents3)
		}
	})
}

func TestFileEndpointsAndQuirks(t *testing.T) {
	ctx := context.Background()

	t.Run("List happy and public field", func(t *testing.T) {
		page := 1
		perPage := 50
		mins := 15
		client, _ := newMockClient(t, func(w http.ResponseWriter, r *http.Request) {
			if r.URL.Path != "/api/file/list" {
				t.Errorf("unexpected path: %s", r.URL.Path)
			}
			q := r.URL.Query()
			if q.Get("page") != "1" || q.Get("per_page") != "50" || q.Get("created") != "15" {
				t.Errorf("unexpected query: %s", r.URL.RawQuery)
			}
			_, _ = w.Write(loadFixture(t, "file_list.json"))
		})
		res, err := client.Files.List(ctx, &doodstream.FileListOptions{
			Page:              &page,
			PerPage:           &perPage,
			CreatedMinutesAgo: &mins,
		})
		if err != nil {
			t.Fatalf("unexpected error: %v", err)
		}
		if res.TotalPages != 1 || res.ResultsTotal != 1 || res.Results != 1 || len(res.Files) != 1 {
			t.Errorf("unexpected page: %+v", res)
		}

		client2, _ := newMockClient(t, func(w http.ResponseWriter, r *http.Request) {
			if r.URL.Query().Get("created") != "2026-05-01 12:30:00" {
				t.Errorf("unexpected created timestamp: %s", r.URL.RawQuery)
			}
			_, _ = w.Write(loadFixture(t, "file_list_public_field.json"))
		})
		res2, err := client2.Files.List(ctx, &doodstream.FileListOptions{
			CreatedTimestamp: "2026-05-01 12:30:00",
		})
		if err != nil {
			t.Fatalf("unexpected error: %v", err)
		}
		if len(res2.Files) != 2 || !res2.Files[0].IsPublic || res2.Files[1].IsPublic || res2.Files[1].CanPlay {
			t.Errorf("unexpected public/canPlay mapping: %+v", res2.Files)
		}
	})

	t.Run("CheckStatus uses file/check not file/status", func(t *testing.T) {
		client, _ := newMockClient(t, func(w http.ResponseWriter, r *http.Request) {
			if r.URL.Path != "/api/file/check" {
				t.Errorf("expected /api/file/check, got %s", r.URL.Path)
			}
			if r.URL.Query().Get("file_code") != "xxx,yyy" {
				t.Errorf("expected comma-joined file_code, got %q", r.URL.Query().Get("file_code"))
			}
			_, _ = w.Write(loadFixture(t, "file_check.json"))
		})
		items, err := client.Files.CheckStatus(ctx, "xxx", "yyy")
		if err != nil {
			t.Fatalf("unexpected error: %v", err)
		}
		if len(items) != 1 || items[0].FileCode != "xxx" || items[0].Status != "Active" {
			t.Errorf("unexpected status items: %+v", items)
		}
	})

	t.Run("GetInfo", func(t *testing.T) {
		client, _ := newMockClient(t, func(w http.ResponseWriter, r *http.Request) {
			if r.URL.Path != "/api/file/info" {
				t.Errorf("unexpected path: %s", r.URL.Path)
			}
			_, _ = w.Write(loadFixture(t, "file_info.json"))
		})
		items, err := client.Files.GetInfo(ctx, "xxx")
		if err != nil {
			t.Fatalf("unexpected error: %v", err)
		}
		if len(items) != 1 || items[0].LastView != nil || items[0].ProtectedDownload != "/d/zzz" || items[0].FileCode != "xxx" {
			t.Errorf("unexpected file info: %+v", items)
		}
	})

	t.Run("GetImages", func(t *testing.T) {
		client, _ := newMockClient(t, func(w http.ResponseWriter, r *http.Request) {
			if r.URL.Path != "/api/file/image" {
				t.Errorf("unexpected path: %s", r.URL.Path)
			}
			_, _ = w.Write(loadFixture(t, "file_image.json"))
		})
		items, err := client.Files.GetImages(ctx, "xxx")
		if err != nil {
			t.Fatalf("unexpected error: %v", err)
		}
		if len(items) != 1 || items[0].ThumbImg != "https://img.doodcdn.io/thumbnails/xxx.jpg" {
			t.Errorf("unexpected images: %+v", items)
		}
	})

	t.Run("Rename and Move", func(t *testing.T) {
		client, _ := newMockClient(t, func(w http.ResponseWriter, r *http.Request) {
			switch r.URL.Path {
			case "/api/file/rename":
				_, _ = w.Write(loadFixture(t, "file_rename.json"))
			case "/api/file/move":
				_, _ = w.Write(loadFixture(t, "file_move.json"))
			default:
				t.Errorf("unexpected path: %s", r.URL.Path)
			}
		})
		ok, err := client.Files.Rename(ctx, "xxx", "New Title")
		if err != nil || !ok {
			t.Errorf("Rename failed: %v, %v", ok, err)
		}
		ok, err = client.Files.Move(ctx, "xxx", "0")
		if err != nil || !ok {
			t.Errorf("Move failed: %v, %v", ok, err)
		}
	})

	t.Run("Search live array and doc quirks", func(t *testing.T) {
		for _, fx := range []string{"search_videos.json", "search_videos_live_array.json"} {
			client, _ := newMockClient(t, func(w http.ResponseWriter, r *http.Request) {
				if r.URL.Path != "/api/search/videos" {
					t.Errorf("unexpected path: %s", r.URL.Path)
				}
				_, _ = w.Write(loadFixture(t, fx))
			})
			items, err := client.Files.Search(ctx, "test")
			if err != nil || len(items) != 1 || !items[0].IsPublic {
				t.Errorf("%s failed: len=%d err=%v", fx, len(items), err)
			}
		}

		for _, body := range [][]byte{
			loadFixture(t, "search_videos_doc_string_true.json"),
			[]byte(`{"msg":"OK","status":200,"result":null}`),
			[]byte(`{"msg":"OK","status":200,"result":""}`),
			[]byte(`{"msg":"OK","status":200,"result":"false"}`),
			[]byte(`{"msg":"OK","status":200,"result":{}}`),
		} {
			client, _ := newMockClient(t, func(w http.ResponseWriter, r *http.Request) {
				_, _ = w.Write(body)
			})
			items, err := client.Files.Search(ctx, "test")
			if err != nil || items == nil || len(items) != 0 {
				t.Errorf("body %s expected empty slice, got %#v, %v", body, items, err)
			}
		}

		// Strict rejection of arbitrary non-empty strings/objects with exact-key redaction
		for _, body := range []string{
			`{"msg":"OK","status":200,"result":"unexpected error with ` + testAPIKey + `"}`,
			`{"msg":"OK","status":200,"result":{"bad":"` + testAPIKey + `"}}`,
		} {
			client, _ := newMockClient(t, func(w http.ResponseWriter, r *http.Request) {
				_, _ = w.Write([]byte(body))
			})
			_, err := client.Files.Search(ctx, "test")
			var apiErr *doodstream.APIError
			if !errors.As(err, &apiErr) {
				t.Fatalf("expected *APIError for %s, got %T (%v)", body, err, err)
			}
			if strings.Contains(err.Error(), testAPIKey) || strings.Contains(apiErr.BodySnippet, testAPIKey) {
				t.Errorf("API key leaked in search error: %q / %q", err.Error(), apiErr.BodySnippet)
			}
		}
	})
}

func TestEnvelopeErrorMapping(t *testing.T) {
	ctx := context.Background()

	t.Run("API-level 403 inside HTTP 200", func(t *testing.T) {
		client, _ := newMockClient(t, func(w http.ResponseWriter, r *http.Request) {
			_, _ = w.Write(loadFixture(t, "error_invalid_key_403.json"))
		})
		_, err := client.Account.GetInfo(ctx)
		var authErr *doodstream.AuthenticationError
		if !errors.As(err, &authErr) {
			t.Fatalf("expected *AuthenticationError, got %T (%v)", err, err)
		}
		if authErr.Status != 403 {
			t.Errorf("expected status 403, got %d", authErr.Status)
		}
	})

	t.Run("API-level 404 inside HTTP 200", func(t *testing.T) {
		client, _ := newMockClient(t, func(w http.ResponseWriter, r *http.Request) {
			_, _ = w.Write(loadFixture(t, "error_not_found_404.json"))
		})
		_, err := client.Account.GetInfo(ctx)
		var notFoundErr *doodstream.NotFoundError
		if !errors.As(err, &notFoundErr) {
			t.Fatalf("expected *NotFoundError, got %T (%v)", err, err)
		}
	})

	t.Run("API-level string 429 inside HTTP 200", func(t *testing.T) {
		client, _ := newMockClient(t, func(w http.ResponseWriter, r *http.Request) {
			_, _ = w.Write(loadFixture(t, "error_rate_limit_429_string_status.json"))
		})
		_, err := client.Account.GetInfo(ctx)
		var rlErr *doodstream.RateLimitError
		if !errors.As(err, &rlErr) {
			t.Fatalf("expected *RateLimitError, got %T (%v)", err, err)
		}
	})

	t.Run("Missing or null status requires explicit 200", func(t *testing.T) {
		for _, body := range []string{
			`{"msg":"OK","result":{}}`,
			`{"msg":"OK","status":null,"result":{}}`,
		} {
			client, _ := newMockClient(t, func(w http.ResponseWriter, r *http.Request) {
				_, _ = w.Write([]byte(body))
			})
			_, err := client.Account.GetInfo(ctx)
			var apiErr *doodstream.APIError
			if !errors.As(err, &apiErr) {
				t.Fatalf("body %s: expected *APIError, got %T (%v)", body, err, err)
			}
		}

		for _, msg := range []string{"Invalid key", "Invalid API key", "Wrong auth"} {
			client, _ := newMockClient(t, func(w http.ResponseWriter, r *http.Request) {
				_, _ = w.Write([]byte(`{"msg":"` + msg + `","status":null}`))
			})
			_, err := client.Account.GetInfo(ctx)
			var authErr *doodstream.AuthenticationError
			if !errors.As(err, &authErr) {
				t.Fatalf("msg %q: expected *AuthenticationError, got %T (%v)", msg, err, err)
			}
		}
	})

	t.Run("HTTP 429 with body status 500 preserves RateLimitError", func(t *testing.T) {
		client, _ := newMockClient(t, func(w http.ResponseWriter, r *http.Request) {
			w.WriteHeader(http.StatusTooManyRequests)
			_, _ = w.Write([]byte(`{"msg":"Slow down","status":500}`))
		})
		_, err := client.Account.GetInfo(ctx)
		var rlErr *doodstream.RateLimitError
		if !errors.As(err, &rlErr) {
			t.Fatalf("expected *RateLimitError, got %T (%v)", err, err)
		}
		if rlErr.Status != 429 {
			t.Errorf("expected status 429, got %d", rlErr.Status)
		}
	})
}
