# frozen_string_literal: true

require_relative "spec_helper"

RSpec.describe "DoodStreamSDK Contract & Canonical Fixtures" do
  let(:api_key) { "SUPER_SECRET_KEY_12345" }
  let(:base_url) { "https://doodapi.co/api" }
  let(:client) do
    DoodStreamSDK::Client.new(
      api_key: api_key,
      base_url: "#{base_url}/",
      embed_base_url: "https://dood.so/",
      max_retries: 0
    )
  end

  def stub_api(path, body:, status: 200, query: nil, headers: { "Content-Type" => "application/json" })
    expected_query = hash_including("key" => api_key)
    expected_query = hash_including(query.merge("key" => api_key)) if query
    stub_request(:get, "#{base_url}#{path}")
      .with(query: expected_query)
      .to_return(status: status, body: body, headers: headers)
  end

  describe "manifest coverage" do
    it "has exactly 33 canonical fixtures" do
      manifest = load_manifest
      expect(manifest["fixtures"].length).to eq(33)
    end
  end

  describe "AccountService" do
    it "parses account_info.json with typo and numeric string storage" do
      stub_api("/account/info", body: read_fixture("account_info.json"))
      info = client.account.info

      expect(info).to be_a(DoodStreamSDK::AccountInfo)
      expect(info).to be_frozen
      expect(info.email).to eq("email@test.com")
      expect(info.balance).to eq("0.00000")
      expect(info.storage_used).to eq(24_186_265)
      expect(info.storage_left).to eq(128_824_832_615)
      expect(info.is_storage_unlimited).to be(false)
      expect(info.premium_expire).to eq("2025-10-24 21:00:00")
    end

    it "parses account_info_premium_typo_and_string_storage.json" do
      stub_api("/account/info", body: read_fixture("account_info_premium_typo_and_string_storage.json"))
      info = client.account.info

      expect(info.storage_left).to eq(128_824_832_615)
      expect(info.is_storage_unlimited).to be(false)
      expect(info.premium_expire).to eq("2025-10-24 21:00:00")
    end

    it "parses account_info_unlimited_storage.json" do
      stub_api("/account/info", body: read_fixture("account_info_unlimited_storage.json"))
      info = client.account.info

      expect(info.balance).to eq("12.50000")
      expect(info.storage_left).to be_nil
      expect(info.is_storage_unlimited).to be(true)
      expect(info.premium_expire).to eq("2027-12-31 23:59:59")
    end

    it "falls back from empty premim_expire to premium_expire" do
      body = JSON.generate(
        msg: "OK",
        status: 200,
        server_time: "2026-01-01 00:00:00",
        result: {
          email: "a@b.com",
          balance: "1.00000",
          storage_used: 100,
          storage_left: 200,
          premim_expire: "",
          premium_expire: "2028-05-01 12:00:00"
        }
      )
      stub_api("/account/info", body: body)
      expect(client.account.info.premium_expire).to eq("2028-05-01 12:00:00")
    end

    it "falls back from missing premim_expire to premium_expire" do
      body = JSON.generate(
        msg: "OK",
        status: 200,
        result: {
          email: "a@b.com",
          balance: "1.00000",
          storage_used: 100,
          storage_left: 200,
          premium_expire: "2029-01-01 00:00:00"
        }
      )
      stub_api("/account/info", body: body)
      expect(client.account.info.premium_expire).to eq("2029-01-01 00:00:00")
    end

    it "parses account_stats.json with query params" do
      stub_api(
        "/account/stats",
        body: read_fixture("account_stats.json"),
        query: { "last" => "7", "from_date" => "2017-08-11", "to_date" => "2017-08-12" }
      )
      stats = client.account.stats(last: 7, from_date: "2017-08-11", to_date: "2017-08-12")
      expect(stats.length).to eq(2)
      stat = stats.first
      expect(stat).to be_a(DoodStreamSDK::AccountStat)
      expect(stat).to be_frozen
      expect(stat.day).to eq("2017-08-11")
      expect(stat.views).to eq(0)
      expect(stat.downloads).to eq(0)
      expect(stat.profit_views).to eq("0.00000")
      expect(stat.profit_total).to eq("0.00000")
    end

    it "normalizes account_stats_empty_object.json to []" do
      stub_api("/account/stats", body: read_fixture("account_stats_empty_object.json"))
      expect(client.account.stats).to eq([])
    end

    it "rejects non-empty object or string in account/stats" do
      stub_api("/account/stats", body: JSON.generate(msg: "OK", status: 200, result: { bad: api_key }))
      expect { client.account.stats }.to raise_error(DoodStreamSDK::ApiError) do |err|
        expect(err.message).not_to include(api_key)
      end

      stub_api("/account/stats", body: JSON.generate(msg: "OK", status: 200, result: "oops #{api_key}"))
      expect { client.account.stats }.to raise_error(DoodStreamSDK::ApiError) do |err|
        expect(err.message).not_to include(api_key)
      end
    end

    it "parses dmca_list.json with pagination params" do
      stub_api("/dmca/list", body: read_fixture("dmca_list.json"), query: { "per_page" => "50", "page" => "2" })
      items = client.account.dmca_list(per_page: 50, page: 2)
      expect(items.length).to eq(1)
      item = items.first
      expect(item).to be_a(DoodStreamSDK::DmcaItem)
      expect(item).to be_frozen
      expect(item.file_code).to eq("xxx")
      expect(item.fld_id).to eq("0")
    end

    it "rejects unexpected shapes in dmca/list" do
      stub_api("/dmca/list", body: JSON.generate(msg: "OK", status: 200, result: { not: "array" }))
      expect { client.account.dmca_list }.to raise_error(DoodStreamSDK::ApiError)
    end
  end

  describe "UploadService" do
    it "parses upload_server.json" do
      stub_api("/upload/server", body: read_fixture("upload_server.json"))
      expect(client.upload.server).to eq("https://xxx.cloudatacdn.com/upload/01")
    end

    it "parses upload_local_file.json via upload_file" do
      stub_request(:post, "https://xxx.cloudatacdn.com/upload/01?#{api_key}")
        .to_return(status: 200, body: read_fixture("upload_local_file.json"), headers: { "Content-Type" => "application/json" })

      uploaded = client.upload.upload_file(
        StringIO.new("video-bytes"),
        filename: "video.mp4",
        upload_server_url: "https://xxx.cloudatacdn.com/upload/01",
        fld_id: "42"
      )
      expect(uploaded).to be_a(DoodStreamSDK::UploadedFile)
      expect(uploaded).to be_frozen
      expect(uploaded.file_code).to eq("xxx")
      expect(uploaded.protected_download).to eq("https://dood.to/d/zzz")
      expect(uploaded.size).to eq(123_456)
      expect(uploaded.length).to eq(123_456)
      expect(uploaded.canplay).to be(true)
    end

    it "parses file_clone.json" do
      stub_api("/file/clone", body: read_fixture("file_clone.json"), query: { "file_code" => "abc", "fld_id" => "5" })
      cloned = client.upload.clone_file("abc", fld_id: "5")
      expect(cloned).to be_a(DoodStreamSDK::ClonedFile)
      expect(cloned).to be_frozen
      expect(cloned.file_code).to eq("xxx")
      expect(cloned.protected_download).to eq("https://dood.la/d/yyy")
    end
  end

  describe "RemoteUploadService" do
    it "parses remote_upload_add.json" do
      stub_api(
        "/upload/url",
        body: read_fixture("remote_upload_add.json"),
        query: { "url" => "https://example.com/v.mp4", "fld_id" => "0", "new_title" => "My Video" }
      )
      res = client.remote_upload.add("https://example.com/v.mp4", fld_id: "0", new_title: "My Video")
      expect(res).to be_a(DoodStreamSDK::RemoteUploadAddResult)
      expect(res).to be_frozen
      expect(res.file_code).to eq("98zukoh5jqiw")
      expect(res.total_slots).to eq(100)
      expect(res.used_slots).to eq(0)
    end

    it "parses remote_upload_list.json" do
      stub_api("/urlupload/list", body: read_fixture("remote_upload_list.json"))
      items = client.remote_upload.list
      expect(items.length).to eq(1)
      expect(items.first).to be_a(DoodStreamSDK::RemoteUploadItem)
      expect(items.first.folder_id).to eq("0")
      expect(items.first.bytes_total).to eq(0)
      expect(items.first.bytes_downloaded).to eq(0)
    end

    it "parses remote_upload_status.json" do
      stub_api("/urlupload/status", body: read_fixture("remote_upload_status.json"), query: { "file_code" => "hjsnr087johj" })
      items = client.remote_upload.status("hjsnr087johj")
      expect(items.first.file_code).to eq("hjsnr087johj")
    end

    it "parses remote_upload_slots.json" do
      stub_api("/urlupload/slots", body: read_fixture("remote_upload_slots.json"))
      slots = client.remote_upload.slots
      expect(slots).to be_a(DoodStreamSDK::RemoteUploadSlots)
      expect(slots.total_slots).to eq(100)
      expect(slots.used_slots).to eq(10)
    end

    it "parses remote_upload_actions.json for all convenience helpers" do
      stub_api("/urlupload/actions", body: read_fixture("remote_upload_actions.json"), query: { "restart_errors" => "1" })
      res = client.remote_upload.restart_errors
      expect(res).to be_a(DoodStreamSDK::RemoteUploadActionResult)
      expect(res).to be_frozen
      expect(res.status).to eq(200)
      expect(res.msg).to eq("Errors restarted")
      expect(res.server_time).to eq("2017-08-11 04:30:07")

      stub_api("/urlupload/actions", body: read_fixture("remote_upload_actions.json"), query: { "clear_errors" => "1" })
      expect(client.remote_upload.clear_errors.status).to eq(200)

      stub_api("/urlupload/actions", body: read_fixture("remote_upload_actions.json"), query: { "clear_all" => "1" })
      expect(client.remote_upload.clear_all.status).to eq(200)

      stub_api("/urlupload/actions", body: read_fixture("remote_upload_actions.json"), query: { "delete_code" => "abc123" })
      expect(client.remote_upload.delete_transfer("abc123").status).to eq(200)
    end
  end

  describe "FolderService" do
    it "parses folder_create.json" do
      stub_api("/folder/create", body: read_fixture("folder_create.json"), query: { "name" => "Movies", "parent_id" => "0" })
      res = client.folders.create("Movies", parent_id: "0")
      expect(res).to be_a(DoodStreamSDK::FolderCreateResult)
      expect(res.fld_id).to eq("1234567")
    end

    it "parses folder_rename.json and folder_rename_string_true.json" do
      stub_api("/folder/rename", body: read_fixture("folder_rename.json"), query: { "fld_id" => "123", "name" => "New" })
      expect(client.folders.rename("123", "New")).to be(true)

      stub_api("/folder/rename", body: read_fixture("folder_rename_string_true.json"), query: { "fld_id" => "123", "name" => "New2" })
      expect(client.folders.rename("123", "New2")).to be(true)
    end

    it "parses folder_list.json and folder_list_only_folders_missing_files.json" do
      stub_api("/folder/list", body: read_fixture("folder_list.json"), query: { "fld_id" => "0", "only_folders" => "0" })
      res = client.folders.list(fld_id: "0", only_folders: false)
      expect(res).to be_a(DoodStreamSDK::FolderListResult)
      expect(res).to be_frozen
      expect(res.folders.length).to eq(1)
      expect(res.files.length).to eq(1)
      expect(res.files.first.is_public).to be(true)
      expect(res.files.first.canplay).to be(true)

      stub_api("/folder/list", body: read_fixture("folder_list_only_folders_missing_files.json"), query: { "fld_id" => "0", "only_folders" => "1" })
      res2 = client.folders.list(only_folders: true)
      expect(res2.folders.length).to eq(1)
      expect(res2.files).to eq([])
    end
  end

  describe "FileService" do
    it "parses file_list.json and file_list_public_field.json" do
      stub_api(
        "/file/list",
        body: read_fixture("file_list.json"),
        query: { "page" => "1", "per_page" => "200", "fld_id" => "0", "created" => "2024-02-29 12:34:56" }
      )
      page = client.files.list(page: 1, per_page: 200, fld_id: "0", created: "2024-02-29 12:34:56")
      expect(page).to be_a(DoodStreamSDK::FileListPage)
      expect(page.total_pages).to eq(1)
      expect(page.results_total).to eq(1)
      expect(page.files.first.is_public).to be(true)

      stub_api("/file/list", body: read_fixture("file_list_public_field.json"))
      page2 = client.files.list
      expect(page2.files.map(&:is_public)).to eq([true, false])
    end

    it "validates per_page bounds and created filter calendar/minutes" do
      expect { client.files.list(per_page: 0) }.to raise_error(DoodStreamSDK::ValidationError)
      expect { client.files.list(per_page: 201) }.to raise_error(DoodStreamSDK::ValidationError)
      expect { client.files.list(created: "2023-02-29 00:00:00") }.to raise_error(DoodStreamSDK::ValidationError)
      expect { client.files.list(created: "2024-13-01 00:00:00") }.to raise_error(DoodStreamSDK::ValidationError)
      expect { client.files.list(created: "2024-02-30 12:00:00") }.to raise_error(DoodStreamSDK::ValidationError)
      expect { client.files.list(created: "2024-01-01 24:00:00") }.to raise_error(DoodStreamSDK::ValidationError)
      expect { client.files.list(created: -5) }.to raise_error(DoodStreamSDK::ValidationError)
      expect { client.files.list(created: "invalid") }.to raise_error(DoodStreamSDK::ValidationError)

      stub_api("/file/list", body: read_fixture("file_list.json"), query: { "created" => "0" })
      expect(client.files.list(created: 0).total_pages).to eq(1)
    end

    it "parses file_check.json joining multiple file codes" do
      stub_api("/file/check", body: read_fixture("file_check.json"), query: { "file_code" => "aaa,bbb" })
      items = client.files.check(%w[aaa bbb])
      expect(items.first).to be_a(DoodStreamSDK::FileStatusItem)
      expect(items.first.file_code).to eq("xxx")
      expect(items.first.status).to eq("Active")
    end

    it "parses file_info.json normalizing empty last_view to nil" do
      stub_api("/file/info", body: read_fixture("file_info.json"), query: { "file_code" => "xxx" })
      items = client.files.info("xxx")
      item = items.first
      expect(item).to be_a(DoodStreamSDK::FileInfoItem)
      expect(item.file_code).to eq("xxx")
      expect(item.protected_download).to eq("/d/zzz")
      expect(item.last_view).to be_nil
    end

    it "parses file_image.json" do
      stub_api("/file/image", body: read_fixture("file_image.json"), query: { "file_code" => "xxx" })
      items = client.files.images("xxx")
      expect(items.first).to be_a(DoodStreamSDK::FileImageItem)
      expect(items.first.thumb_img).to eq("https://img.doodcdn.io/thumbnails/xxx.jpg")
    end

    it "parses file_rename.json and file_move.json" do
      stub_api("/file/rename", body: read_fixture("file_rename.json"), query: { "file_code" => "xxx", "title" => "New" })
      expect(client.files.rename("xxx", "New")).to be(true)

      stub_api("/file/move", body: read_fixture("file_move.json"), query: { "file_code" => "xxx", "fld_id" => "0" })
      expect(client.files.move("xxx", "0")).to be(true)
    end

    it "parses search_videos.json, search_videos_live_array.json, search_videos_doc_string_true.json" do
      stub_api("/search/videos", body: read_fixture("search_videos.json"), query: { "search_term" => "cat" })
      expect(client.files.search("cat").first.is_public).to be(true)

      stub_api("/search/videos", body: read_fixture("search_videos_live_array.json"), query: { "search_term" => "dog" })
      expect(client.files.search("dog").length).to eq(1)

      stub_api("/search/videos", body: read_fixture("search_videos_doc_string_true.json"), query: { "search_term" => "none" })
      expect(client.files.search("none")).to eq([])

      ["", "false", " TRUE ", {}].each do |val|
        stub_api("/search/videos", body: JSON.generate(msg: "OK", status: 200, result: val), query: { "search_term" => "q" })
        expect(client.files.search("q")).to eq([])
      end
    end

    it "rejects arbitrary non-empty string or non-empty object in search/videos with redaction" do
      stub_api("/search/videos", body: JSON.generate(msg: "OK", status: 200, result: "unexpected #{api_key}"), query: { "search_term" => "q" })
      expect { client.files.search("q") }.to raise_error(DoodStreamSDK::ApiError) do |err|
        expect(err.message).not_to include(api_key)
      end

      stub_api("/search/videos", body: JSON.generate(msg: "OK", status: 200, result: { key: api_key }), query: { "search_term" => "q" })
      expect { client.files.search("q") }.to raise_error(DoodStreamSDK::ApiError) do |err|
        expect(err.message).not_to include(api_key)
      end
    end
  end

  describe "Envelope & error mapping parity" do
    it "maps error fixtures inside HTTP 200" do
      stub_api("/account/info", body: read_fixture("error_invalid_key_403.json"), status: 200)
      expect { client.account.info }.to raise_error(DoodStreamSDK::AuthenticationError)

      stub_api("/file/info", body: read_fixture("error_not_found_404.json"), status: 200, query: { "file_code" => "missing" })
      expect { client.files.info("missing") }.to raise_error(DoodStreamSDK::NotFoundError)

      stub_api("/account/info", body: read_fixture("error_rate_limit_429_string_status.json"), status: 200)
      expect { client.account.info }.to raise_error(DoodStreamSDK::RateLimitError)
    end

    it "never downgrades HTTP 429 when envelope status is 500" do
      stub_api("/account/info", body: JSON.generate(msg: "Server Error", status: 500), status: 429)
      expect { client.account.info }.to raise_error(DoodStreamSDK::RateLimitError)
    end

    it "overrides non-2xx HTTP 500 when envelope status is in {401, 403, 404, 429}" do
      stub_api("/account/info", body: JSON.generate(msg: "Too Many Requests", status: "429"), status: 500)
      expect { client.account.info }.to raise_error(DoodStreamSDK::RateLimitError)

      stub_api("/account/info", body: JSON.generate(msg: "Denied", status: 403), status: 500)
      expect { client.account.info }.to raise_error(DoodStreamSDK::AuthenticationError)

      stub_api("/account/info", body: JSON.generate(msg: "Missing", status: 404), status: 500)
      expect { client.account.info }.to raise_error(DoodStreamSDK::NotFoundError)
    end

    it "treats missing/null status on HTTP 2xx strictly (3 canonical auth phrases only)" do
      ["Invalid key", "INVALID API KEY", "wrong auth please"].each do |msg|
        stub_api("/account/info", body: JSON.generate(msg: msg))
        expect { client.account.info }.to raise_error(DoodStreamSDK::AuthenticationError)
      end

      ["auth failed", "OK"].each do |msg|
        stub_api("/account/info", body: JSON.generate(msg: msg, status: nil))
        expect { client.account.info }.to raise_error(DoodStreamSDK::ApiError)
      end
    end

    it "treats 3xx HTTP responses as non-2xx ApiError" do
      stub_api("/account/info", body: "<html>Moved</html>", status: 302, headers: { "Content-Type" => "text/html" })
      expect { client.account.info }.to raise_error(DoodStreamSDK::ApiError) do |err|
        expect(err.http_status).to eq(302)
      end
    end

    it "handles upload_cdn_html_error.txt as ApiError with redacted snippet" do
      html = read_fixture("upload_cdn_html_error.txt")
      stub_request(:post, "https://xxx.cloudatacdn.com/upload/01?#{api_key}")
        .to_return(status: 502, body: html, headers: { "Content-Type" => "text/html" })

      expect do
        client.upload.upload_file(
          StringIO.new("data"),
          filename: "a.mp4",
          upload_server_url: "https://xxx.cloudatacdn.com/upload/01"
        )
      end.to raise_error(DoodStreamSDK::ApiError) do |err|
        expect(err.http_status).to eq(502)
        expect(err.snippet).to include("502 Bad Gateway")
      end
    end

    it "maps non-JSON 401/403 to AuthenticationError and non-JSON 404 to NotFoundError with redaction" do
      [401, 403].each do |status_code|
        stub_api(
          "/account/info",
          body: "<html>Denied for #{api_key}</html>",
          status: status_code,
          headers: { "Content-Type" => "text/html" }
        )
        expect { client.account.info }.to raise_error(DoodStreamSDK::AuthenticationError) do |err|
          expect(err.status).to eq(status_code)
          expect(err.http_status).to eq(status_code)
          expect(err.snippet).not_to include(api_key)
          expect(err.snippet).to include("[REDACTED]")
        end
      end

      stub_api(
        "/file/info",
        body: "<html>Not Found #{api_key}</html>",
        status: 404,
        query: { "file_code" => "missing" },
        headers: { "Content-Type" => "text/html" }
      )
      expect { client.files.info("missing") }.to raise_error(DoodStreamSDK::NotFoundError) do |err|
        expect(err.status).to eq(404)
        expect(err.http_status).to eq(404)
        expect(err.snippet).not_to include(api_key)
        expect(err.snippet).to include("[REDACTED]")
      end
    end
  end
end
