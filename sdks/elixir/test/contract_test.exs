defmodule DoodStreamSDK.ContractTest do
  use ExUnit.Case, async: true

  alias DoodStreamSDK.Account
  alias DoodStreamSDK.Domain.AccountInfo
  alias DoodStreamSDK.Domain.AccountStat
  alias DoodStreamSDK.Domain.ClonedFile
  alias DoodStreamSDK.Domain.DmcaItem
  alias DoodStreamSDK.Domain.FileImageItem
  alias DoodStreamSDK.Domain.FileInfoItem
  alias DoodStreamSDK.Domain.FileListItem
  alias DoodStreamSDK.Domain.FileListPage
  alias DoodStreamSDK.Domain.FileStatusItem
  alias DoodStreamSDK.Domain.FolderCreateResult
  alias DoodStreamSDK.Domain.FolderListResult
  alias DoodStreamSDK.Domain.RemoteUploadActionResult
  alias DoodStreamSDK.Domain.RemoteUploadAddResult
  alias DoodStreamSDK.Domain.RemoteUploadItem
  alias DoodStreamSDK.Domain.RemoteUploadSlots
  alias DoodStreamSDK.Domain.UploadedFile
  alias DoodStreamSDK.Error
  alias DoodStreamSDK.Files
  alias DoodStreamSDK.Folders
  alias DoodStreamSDK.RemoteUpload
  alias DoodStreamSDK.TestFixtures
  alias DoodStreamSDK.Upload

  setup {Req.Test, :verify_on_exit!}

  test "Account.info parses account_info.json" do
    Req.Test.expect(__MODULE__, fn conn ->
      assert conn.method == "GET"
      assert conn.request_path == "/api/account/info"
      conn = Plug.Conn.fetch_query_params(conn)
      assert conn.query_params["key"] == "test_secret_key"
      TestFixtures.json_resp(conn, 200, TestFixtures.read!("account_info.json"))
    end)

    client = TestFixtures.client_for(__MODULE__)
    assert {:ok, %AccountInfo{} = info} = Account.info(client)
    assert info.email == "email@test.com"
    assert info.balance == "0.00000"
    assert info.storage_used == 24_186_265
    assert info.storage_left == 128_824_832_615
    assert info.is_storage_unlimited == false
    assert info.premium_expire == "2025-10-24 21:00:00"
  end

  test "Account.info parses numeric string storage_left and unlimited storage fixtures" do
    Req.Test.expect(__MODULE__, fn conn ->
      TestFixtures.json_resp(conn, 200, TestFixtures.read!("account_info_premium_typo_and_string_storage.json"))
    end)

    client = TestFixtures.client_for(__MODULE__)
    assert {:ok, info} = Account.info(client)
    assert info.storage_left == 128_824_832_615
    assert info.is_storage_unlimited == false
    assert info.premium_expire == "2025-10-24 21:00:00"

    Req.Test.expect(__MODULE__, fn conn ->
      TestFixtures.json_resp(conn, 200, TestFixtures.read!("account_info_unlimited_storage.json"))
    end)

    assert {:ok, unlimited} = Account.info(client)
    assert unlimited.storage_left == nil
    assert unlimited.is_storage_unlimited == true
    assert unlimited.balance == "12.50000"
  end

  test "Account.info falls back to premium_expire when premim_expire is empty string" do
    body =
      JSON.encode!(%{
        "msg" => "OK",
        "status" => 200,
        "result" => %{
          "email" => "fallback@test.com",
          "balance" => "1.00000",
          "storage_used" => "100",
          "storage_left" => 200,
          "premim_expire" => "",
          "premium_expire" => "2028-05-01 12:00:00"
        }
      })

    Req.Test.expect(__MODULE__, fn conn ->
      TestFixtures.json_resp(conn, 200, body)
    end)

    client = TestFixtures.client_for(__MODULE__)
    assert {:ok, info} = Account.info(client)
    assert info.premium_expire == "2028-05-01 12:00:00"
  end

  test "Account.stats parses array and empty object quirk, rejects arbitrary non-empty object" do
    Req.Test.expect(__MODULE__, fn conn ->
      assert conn.request_path == "/api/account/stats"
      conn = Plug.Conn.fetch_query_params(conn)
      assert conn.query_params["last"] == "7"
      assert conn.query_params["from_date"] == "2017-08-11"
      assert conn.query_params["to_date"] == "2017-08-12"
      TestFixtures.json_resp(conn, 200, TestFixtures.read!("account_stats.json"))
    end)

    client = TestFixtures.client_for(__MODULE__)
    assert {:ok, [%AccountStat{} = first, _second]} =
             Account.stats(client, last: 7, from_date: "2017-08-11", to_date: "2017-08-12")

    assert first.day == "2017-08-11"
    assert first.views == 0
    assert first.downloads == 0
    assert first.profit_views == "0.00000"
    assert first.profit_total == "0.00000"

    Req.Test.expect(__MODULE__, fn conn ->
      TestFixtures.json_resp(conn, 200, TestFixtures.read!("account_stats_empty_object.json"))
    end)

    assert {:ok, []} = Account.stats(client)

    Req.Test.expect(__MODULE__, fn conn ->
      TestFixtures.json_resp(conn, 200, ~s({"msg":"OK","status":200,"result":{"unexpected":"value","key":"test_secret_key"}}))
    end)

    assert {:error, %Error{type: :api} = err} = Account.stats(client)
    refute String.contains?(err.message, "test_secret_key")
  end

  test "Account.dmca_list parses dmca_list.json and permits per_page > 200" do
    Req.Test.expect(__MODULE__, fn conn ->
      assert conn.request_path == "/api/dmca/list"
      conn = Plug.Conn.fetch_query_params(conn)
      assert conn.query_params["per_page"] == "500"
      assert conn.query_params["page"] == "1"
      TestFixtures.json_resp(conn, 200, TestFixtures.read!("dmca_list.json"))
    end)

    client = TestFixtures.client_for(__MODULE__)
    assert {:ok, [%DmcaItem{} = item]} = Account.dmca_list(client, per_page: 500, page: 1)
    assert item.file_code == "xxx"
    assert item.fld_id == "0"
    assert item.protected_download == "yyy"
  end

  test "Upload.server, upload_file, and clone_file parse fixtures" do
    Req.Test.expect(__MODULE__, fn conn ->
      assert conn.request_path == "/api/upload/server"
      TestFixtures.json_resp(conn, 200, TestFixtures.read!("upload_server.json"))
    end)

    client = TestFixtures.client_for(__MODULE__)
    assert {:ok, "https://xxx.cloudatacdn.com/upload/01"} = Upload.server(client)

    Req.Test.expect(__MODULE__, fn conn ->
      assert conn.method == "POST"
      assert conn.request_path == "/upload/01"
      assert conn.query_string == "test_secret_key"
      _body = IO.iodata_to_binary(Req.Test.raw_body(conn))
      TestFixtures.json_resp(conn, 200, TestFixtures.read!("upload_local_file.json"))
    end)

    assert {:ok, %UploadedFile{} = uploaded} =
             Upload.upload_file(client, ["hello"], "sample.mp4",
               upload_server_url: "https://xxx.cloudatacdn.com/upload/01"
             )

    assert uploaded.file_code == "xxx"
    assert uploaded.protected_download == "https://dood.to/d/zzz"
    assert uploaded.canplay == true
    assert uploaded.size == 123_456
    assert uploaded.length == 123_456

    Req.Test.expect(__MODULE__, fn conn ->
      assert conn.request_path == "/api/file/clone"
      conn = Plug.Conn.fetch_query_params(conn)
      assert conn.query_params["file_code"] == "src123"
      assert conn.query_params["fld_id"] == "9"
      TestFixtures.json_resp(conn, 200, TestFixtures.read!("file_clone.json"))
    end)

    assert {:ok, %ClonedFile{} = cloned} = Upload.clone_file(client, "src123", fld_id: "9")
    assert cloned.file_code == "xxx"
    assert cloned.protected_download == "https://dood.la/d/yyy"
  end

  test "RemoteUpload operations parse all 5 canonical fixtures and helpers" do
    client = TestFixtures.client_for(__MODULE__)

    Req.Test.expect(__MODULE__, fn conn ->
      assert conn.request_path == "/api/upload/url"
      conn = Plug.Conn.fetch_query_params(conn)
      assert conn.query_params["url"] == "https://example.com/video.mp4"
      assert conn.query_params["fld_id"] == "12"
      assert conn.query_params["new_title"] == "My Video"
      TestFixtures.json_resp(conn, 200, TestFixtures.read!("remote_upload_add.json"))
    end)

    assert {:ok, %RemoteUploadAddResult{} = added} =
             RemoteUpload.add(client, "https://example.com/video.mp4", fld_id: "12", new_title: "My Video")

    assert added.file_code == "98zukoh5jqiw"
    assert added.total_slots == 100
    assert added.used_slots == 0

    Req.Test.expect(__MODULE__, fn conn ->
      assert conn.request_path == "/api/urlupload/list"
      TestFixtures.json_resp(conn, 200, TestFixtures.read!("remote_upload_list.json"))
    end)

    assert {:ok, [%RemoteUploadItem{} = list_item]} = RemoteUpload.list(client)
    assert list_item.file_code == "98zukoh5jqiw"
    assert list_item.folder_id == "0"
    assert list_item.bytes_total == 0

    Req.Test.expect(__MODULE__, fn conn ->
      assert conn.request_path == "/api/urlupload/status"
      conn = Plug.Conn.fetch_query_params(conn)
      assert conn.query_params["file_code"] == "hjsnr087johj"
      TestFixtures.json_resp(conn, 200, TestFixtures.read!("remote_upload_status.json"))
    end)

    assert {:ok, [%RemoteUploadItem{file_code: "hjsnr087johj"}]} = RemoteUpload.status(client, "hjsnr087johj")

    Req.Test.expect(__MODULE__, fn conn ->
      assert conn.request_path == "/api/urlupload/slots"
      TestFixtures.json_resp(conn, 200, TestFixtures.read!("remote_upload_slots.json"))
    end)

    assert {:ok, %RemoteUploadSlots{total_slots: 100, used_slots: 10}} = RemoteUpload.slots(client)

    Req.Test.expect(__MODULE__, fn conn ->
      assert conn.request_path == "/api/urlupload/actions"
      conn = Plug.Conn.fetch_query_params(conn)
      assert conn.query_params["restart_errors"] == "1"
      TestFixtures.json_resp(conn, 200, TestFixtures.read!("remote_upload_actions.json"))
    end)

    assert {:ok, %RemoteUploadActionResult{msg: "Errors restarted", status: 200}} =
             RemoteUpload.restart_errors(client)

    for {fun, param, expected} <- [
          {&RemoteUpload.clear_errors/1, "clear_errors", "1"},
          {&RemoteUpload.clear_all/1, "clear_all", "1"}
        ] do
      Req.Test.expect(__MODULE__, fn conn ->
        conn = Plug.Conn.fetch_query_params(conn)
        assert conn.query_params[param] == expected
        TestFixtures.json_resp(conn, 200, TestFixtures.read!("remote_upload_actions.json"))
      end)

      assert {:ok, %RemoteUploadActionResult{status: 200}} = fun.(client)
    end

    Req.Test.expect(__MODULE__, fn conn ->
      conn = Plug.Conn.fetch_query_params(conn)
      assert conn.query_params["delete_code"] == "abc123"
      TestFixtures.json_resp(conn, 200, TestFixtures.read!("remote_upload_actions.json"))
    end)

    assert {:ok, %RemoteUploadActionResult{status: 200}} = RemoteUpload.delete_transfer(client, "abc123")
  end

  test "Folders operations parse all canonical folder fixtures" do
    client = TestFixtures.client_for(__MODULE__)

    Req.Test.expect(__MODULE__, fn conn ->
      assert conn.request_path == "/api/folder/create"
      conn = Plug.Conn.fetch_query_params(conn)
      assert conn.query_params["name"] == "New Folder"
      assert conn.query_params["parent_id"] == "0"
      TestFixtures.json_resp(conn, 200, TestFixtures.read!("folder_create.json"))
    end)

    assert {:ok, %FolderCreateResult{fld_id: "1234567"}} = Folders.create(client, "New Folder", parent_id: "0")

    Req.Test.expect(__MODULE__, fn conn ->
      assert conn.request_path == "/api/folder/rename"
      TestFixtures.json_resp(conn, 200, TestFixtures.read!("folder_rename.json"))
    end)

    assert {:ok, true} = Folders.rename(client, "123", "Renamed")

    Req.Test.expect(__MODULE__, fn conn ->
      TestFixtures.json_resp(conn, 200, TestFixtures.read!("folder_rename_string_true.json"))
    end)

    assert {:ok, true} = Folders.rename(client, "123", "Renamed Again")

    Req.Test.expect(__MODULE__, fn conn ->
      assert conn.request_path == "/api/folder/list"
      conn = Plug.Conn.fetch_query_params(conn)
      assert conn.query_params["fld_id"] == "0"
      TestFixtures.json_resp(conn, 200, TestFixtures.read!("folder_list.json"))
    end)

    assert {:ok, %FolderListResult{folders: [folder], files: [file]}} = Folders.list(client)
    assert folder.fld_id == "123"
    assert file.is_public == true
    assert file.canplay == true

    Req.Test.expect(__MODULE__, fn conn ->
      conn = Plug.Conn.fetch_query_params(conn)
      assert conn.query_params["only_folders"] == "1"
      TestFixtures.json_resp(conn, 200, TestFixtures.read!("folder_list_only_folders_missing_files.json"))
    end)

    assert {:ok, %FolderListResult{folders: [_], files: []}} = Folders.list(client, only_folders: true)
  end

  test "Files operations parse all canonical file and search fixtures" do
    client = TestFixtures.client_for(__MODULE__)

    Req.Test.expect(__MODULE__, fn conn ->
      assert conn.request_path == "/api/file/list"
      conn = Plug.Conn.fetch_query_params(conn)
      assert conn.query_params["page"] == "1"
      assert conn.query_params["per_page"] == "20"
      assert conn.query_params["created"] == "60"
      TestFixtures.json_resp(conn, 200, TestFixtures.read!("file_list.json"))
    end)

    assert {:ok, %FileListPage{total_pages: 1, results: 1, results_total: 1, files: [f]}} =
             Files.list(client, page: 1, per_page: 20, created: 60)

    assert f.is_public == true
    assert f.length == 1234

    Req.Test.expect(__MODULE__, fn conn ->
      TestFixtures.json_resp(conn, 200, TestFixtures.read!("file_list_public_field.json"))
    end)

    assert {:ok, %FileListPage{files: [pub, priv]}} = Files.list(client)
    assert pub.is_public == true
    assert priv.is_public == false
    assert priv.canplay == false

    Req.Test.expect(__MODULE__, fn conn ->
      assert conn.request_path == "/api/file/check"
      conn = Plug.Conn.fetch_query_params(conn)
      assert conn.query_params["file_code"] == "xxx,yyy"
      TestFixtures.json_resp(conn, 200, TestFixtures.read!("file_check.json"))
    end)

    assert {:ok, [%FileStatusItem{file_code: "xxx", status: "Active"}]} = Files.check(client, ["xxx", "yyy"])

    Req.Test.expect(__MODULE__, fn conn ->
      assert conn.request_path == "/api/file/info"
      TestFixtures.json_resp(conn, 200, TestFixtures.read!("file_info.json"))
    end)

    assert {:ok, [%FileInfoItem{} = info]} = Files.info(client, "xxx")
    assert info.file_code == "xxx"
    assert info.protected_download == "/d/zzz"
    assert info.last_view == nil

    Req.Test.expect(__MODULE__, fn conn ->
      assert conn.request_path == "/api/file/image"
      TestFixtures.json_resp(conn, 200, TestFixtures.read!("file_image.json"))
    end)

    assert {:ok, [%FileImageItem{file_code: "xxx", thumb_img: "https://img.doodcdn.io/thumbnails/xxx.jpg"}]} =
             Files.images(client, "xxx")

    Req.Test.expect(__MODULE__, fn conn ->
      assert conn.request_path == "/api/file/rename"
      conn = Plug.Conn.fetch_query_params(conn)
      assert conn.query_params["file_code"] == "xxx"
      assert conn.query_params["title"] == "New Title"
      TestFixtures.json_resp(conn, 200, TestFixtures.read!("file_rename.json"))
    end)

    assert {:ok, true} = Files.rename(client, "xxx", "New Title")

    Req.Test.expect(__MODULE__, fn conn ->
      assert conn.request_path == "/api/file/move"
      conn = Plug.Conn.fetch_query_params(conn)
      assert conn.query_params["file_code"] == "xxx"
      assert conn.query_params["fld_id"] == "0"
      TestFixtures.json_resp(conn, 200, TestFixtures.read!("file_move.json"))
    end)

    assert {:ok, true} = Files.move(client, "xxx", "0")

    Req.Test.expect(__MODULE__, fn conn ->
      assert conn.request_path == "/api/search/videos"
      conn = Plug.Conn.fetch_query_params(conn)
      assert conn.query_params["search_term"] == "test"
      TestFixtures.json_resp(conn, 200, TestFixtures.read!("search_videos.json"))
    end)

    assert {:ok, [%FileListItem{file_code: "xxx", is_public: true}]} = Files.search(client, "test")

    Req.Test.expect(__MODULE__, fn conn ->
      TestFixtures.json_resp(conn, 200, TestFixtures.read!("search_videos_live_array.json"))
    end)

    assert {:ok, [%FileListItem{file_code: "xxx"}]} = Files.search(client, "test")

    Req.Test.expect(__MODULE__, fn conn ->
      TestFixtures.json_resp(conn, 200, TestFixtures.read!("search_videos_doc_string_true.json"))
    end)

    assert {:ok, []} = Files.search(client, "test")
  end

  test "error fixtures and Milestone 2 strict envelope rules" do
    client = TestFixtures.client_for(__MODULE__, "test_secret_key", retry_policy: [max_retries: 0])

    # error_rate_limit_429_string_status.json
    Req.Test.expect(__MODULE__, fn conn ->
      TestFixtures.json_resp(conn, 200, TestFixtures.read!("error_rate_limit_429_string_status.json"), [
        {"retry-after", "5"}
      ])
    end)

    assert {:error, %Error{type: :rate_limit, status: 429, retry_after: 5_000}} = Account.info(client)

    # error_invalid_key_403.json inside HTTP 200
    Req.Test.expect(__MODULE__, fn conn ->
      TestFixtures.json_resp(conn, 200, TestFixtures.read!("error_invalid_key_403.json"))
    end)

    assert {:error, %Error{type: :authentication, status: 403}} = Account.info(client)

    # error_not_found_404.json inside HTTP 200
    Req.Test.expect(__MODULE__, fn conn ->
      TestFixtures.json_resp(conn, 200, TestFixtures.read!("error_not_found_404.json"))
    end)

    assert {:error, %Error{type: :not_found, status: 404}} = Files.info(client, "missing")

    # upload_cdn_html_error.txt (Cloudflare 502)
    Req.Test.expect(__MODULE__, fn conn ->
      TestFixtures.text_resp(conn, 502, TestFixtures.read!("upload_cdn_html_error.txt"))
    end)

    assert {:error, %Error{type: :api, http_status: 502} = cdn_err} =
             Upload.upload_file(client, ["bytes"], "clip.mp4",
               upload_server_url: "https://node1.cloudatacdn.com/upload/01"
             )

    assert String.contains?(cdn_err.snippet, "502 Bad Gateway")

    # HTTP 429 + body status 500 MUST preserve rate_limit (500 is NOT in override allowlist)
    Req.Test.expect(__MODULE__, fn conn ->
      TestFixtures.json_resp(conn, 429, ~s({"msg":"upstream glitch","status":500}), [{"retry-after", "2"}])
    end)

    assert {:error, %Error{type: :rate_limit, status: 429, http_status: 429, retry_after: 2_000}} =
             Account.info(client)

    # HTTP 302 is treated as non-2xx (redirect disabled)
    Req.Test.expect(__MODULE__, fn conn ->
      TestFixtures.text_resp(conn, 302, "Found")
    end)

    assert {:error, %Error{type: :api, http_status: 302}} = Account.info(client)

    # HTTP 200 with missing status and canonical auth phrase -> :authentication
    for phrase <- ["Invalid key", "INVALID API KEY", "wrong auth token"] do
      Req.Test.expect(__MODULE__, fn conn ->
        TestFixtures.json_resp(conn, 200, JSON.encode!(%{"msg" => phrase}))
      end)

      assert {:error, %Error{type: :authentication, status: 403}} = Account.info(client)
    end

    # HTTP 200 with missing status and non-auth msg -> :api
    Req.Test.expect(__MODULE__, fn conn ->
      TestFixtures.json_resp(conn, 200, ~s({"msg":"OK","result":{}}))
    end)

    assert {:error, %Error{type: :api}} = Account.info(client)

    # search/videos rejects arbitrary non-empty strings and non-empty objects
    for bad_result <- ["unexpected", %{"foo" => "bar"}] do
      Req.Test.expect(__MODULE__, fn conn ->
        TestFixtures.json_resp(
          conn,
          200,
          JSON.encode!(%{"msg" => "OK", "status" => 200, "result" => bad_result})
        )
      end)

      assert {:error, %Error{type: :api}} = Files.search(client, "test")
    end
  end

  test "non-JSON 401/403 map to :authentication and non-JSON 404 maps to :not_found with redaction" do
    client = TestFixtures.client_for(__MODULE__, "test_secret_key", retry_policy: [max_retries: 0])

    for status_code <- [401, 403] do
      Req.Test.expect(__MODULE__, fn conn ->
        TestFixtures.text_resp(conn, status_code, "<html>Denied for test_secret_key</html>")
      end)

      assert {:error, %Error{type: :authentication, status: ^status_code, http_status: ^status_code} = err} =
               Account.info(client)

      refute String.contains?(err.snippet, "test_secret_key")
      assert String.contains?(err.snippet, "[REDACTED]")
    end

    Req.Test.expect(__MODULE__, fn conn ->
      TestFixtures.text_resp(conn, 404, "<html>Not Found test_secret_key</html>")
    end)

    assert {:error, %Error{type: :not_found, status: 404, http_status: 404} = err} =
             Files.info(client, "missing")

    refute String.contains?(err.snippet, "test_secret_key")
    assert String.contains?(err.snippet, "[REDACTED]")
  end
end
