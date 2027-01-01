defmodule DoodStreamSDK.UploadStreamingTest do
  use ExUnit.Case, async: true

  alias DoodStreamSDK.Error
  alias DoodStreamSDK.Infrastructure.ReqTransport
  alias DoodStreamSDK.Domain.MultipartUpload
  alias DoodStreamSDK.TestFixtures
  alias DoodStreamSDK.Upload

  setup {Req.Test, :verify_on_exit!}

  test "upload_file_from_path streams via File.stream! and retries 429 reusing same upload_server_url" do
    tmp_path = Path.join(System.tmp_dir!(), "doodstream_elixir_upload_#{System.unique_integer([:positive])}.bin")
    payload = String.duplicate("video-chunk-", 6_000)
    File.write!(tmp_path, payload)
    on_exit(fn -> File.rm(tmp_path) end)

    {:ok, seen} = Agent.start_link(fn -> [] end)

    Req.Test.expect(__MODULE__, 3, fn conn ->
      body = IO.iodata_to_binary(Req.Test.raw_body(conn))
      Agent.update(seen, fn acc -> [{conn.method, conn.request_path, conn.query_string, body} | acc] end)

      case conn.request_path do
        "/api/upload/server" ->
          TestFixtures.json_resp(conn, 200, TestFixtures.read!("upload_server.json"))

        "/upload/01" ->
          attempt = Agent.get(seen, fn list -> Enum.count(list, fn {_m, p, _q, _b} -> p == "/upload/01" end) end)

          if attempt == 1 do
            TestFixtures.json_resp(conn, 429, TestFixtures.read!("error_rate_limit_429_string_status.json"), [
              {"retry-after", "0"}
            ])
          else
            TestFixtures.json_resp(conn, 200, TestFixtures.read!("upload_local_file.json"))
          end
      end
    end)

    client = TestFixtures.client_for(__MODULE__, "upload_key", retry_policy: [max_retries: 2])
    assert {:ok, uploaded} = Upload.upload_file_from_path(client, tmp_path, fld_id: "42")
    assert uploaded.file_code == "xxx"

    calls = seen |> Agent.get(& &1) |> Enum.reverse()
    assert length(calls) == 3
    assert [{"GET", "/api/upload/server", _, _}, {"POST", "/upload/01", "upload_key", body1}, {"POST", "/upload/01", "upload_key", body2}] = calls
    assert String.contains?(body1, payload)
    assert String.contains?(body2, payload)
    assert String.contains?(body1, ~s(name="fld_id"\r\n\r\n42\r\n))
    Agent.stop(seen)
  end

  test "upload_file non-replayable Enumerable is NEVER retried on 429 or 503" do
    client = TestFixtures.client_for(__MODULE__, "upload_key", retry_policy: [max_retries: 3])

    Req.Test.expect(__MODULE__, 1, fn conn ->
      _body = IO.iodata_to_binary(Req.Test.raw_body(conn))
      TestFixtures.json_resp(conn, 429, TestFixtures.read!("error_rate_limit_429_string_status.json"), [
        {"retry-after", "0"}
      ])
    end)

    one_shot = Stream.take(["chunk1", "chunk2"], 2)

    assert {:error, %Error{type: :rate_limit, status: 429}} =
             Upload.upload_file(client, one_shot, "stream.mp4",
               upload_server_url: "https://node1.cloudatacdn.com/upload/01"
             )

    Req.Test.expect(__MODULE__, 1, fn conn ->
      _body = IO.iodata_to_binary(Req.Test.raw_body(conn))
      TestFixtures.text_resp(conn, 503, "Unavailable")
    end)

    assert {:error, %Error{type: :api, http_status: 503}} =
             Upload.upload_file(client, ["only"], "stream.mp4",
               upload_server_url: "https://node1.cloudatacdn.com/upload/01"
             )
  end

  test "upload_file_replayable retries 429 via factory and never retries 503" do
    client = TestFixtures.client_for(__MODULE__, "upload_key", retry_policy: [max_retries: 2])
    {:ok, factory_calls} = Agent.start_link(fn -> 0 end)

    factory = fn ->
      n = Agent.get_and_update(factory_calls, fn c -> {c + 1, c + 1} end)
      ["attempt-#{n}"]
    end

    Req.Test.expect(__MODULE__, 2, fn conn ->
      attempt = Agent.get(factory_calls, & &1)
      _body = IO.iodata_to_binary(Req.Test.raw_body(conn))

      if attempt == 1 do
        TestFixtures.json_resp(conn, 429, TestFixtures.read!("error_rate_limit_429_string_status.json"), [
          {"retry-after", "0"}
        ])
      else
        TestFixtures.json_resp(conn, 200, TestFixtures.read!("upload_local_file.json"))
      end
    end)

    assert {:ok, uploaded} =
             Upload.upload_file_replayable(client, factory, "replay.mp4",
               upload_server_url: "https://node1.cloudatacdn.com/upload/01"
             )

    assert uploaded.file_code == "xxx"
    assert Agent.get(factory_calls, & &1) == 2

    Req.Test.expect(__MODULE__, 1, fn conn ->
      _body = IO.iodata_to_binary(Req.Test.raw_body(conn))
      TestFixtures.text_resp(conn, 503, "Unavailable")
    end)

    assert {:error, %Error{type: :api, http_status: 503}} =
             Upload.upload_file_replayable(client, factory, "replay.mp4",
               upload_server_url: "https://node1.cloudatacdn.com/upload/01"
             )

    assert Agent.get(factory_calls, & &1) == 3
    Agent.stop(factory_calls)
  end

  test "POST upload does NOT follow 307/308 redirects" do
    client = TestFixtures.client_for(__MODULE__, "upload_key", retry_policy: [max_retries: 2])

    for status <- [307, 308] do
      Req.Test.expect(__MODULE__, 1, fn conn ->
        _body = IO.iodata_to_binary(Req.Test.raw_body(conn))

        conn
        |> Plug.Conn.put_resp_header("location", "https://other.example.com/upload/02")
        |> Plug.Conn.send_resp(status, "Redirect")
      end)

      assert {:error, %Error{type: :api, http_status: ^status}} =
               Upload.upload_file(client, ["data"], "video.mp4",
                 upload_server_url: "https://node1.cloudatacdn.com/upload/01"
               )
    end
  end

  test "multipart builder escapes backslash before quote and sanitizes CR/LF and control chars" do
    upload = %MultipartUpload{
      source: ["BODY"],
      filename: "bad\\name\"evil\r\n.mp4",
      content_type: "video/mp4\r\nX-Injected: yes\x00",
      replayable: false
    }

    payload =
      ReqTransport.build_multipart_stream(
        "test-boundary",
        [{"api_key", "k\r\n1"}],
        upload
      )
      |> Enum.to_list()
      |> IO.iodata_to_binary()

    assert String.contains?(payload, ~s(filename="bad\\\\name\\"evil.mp4"))
    assert String.contains?(payload, "Content-Type: video/mp4X-Injected: yes\r\n\r\nBODY")
    assert String.contains?(payload, "name=\"api_key\"\r\n\r\nk1\r\n")
    refute String.contains?(payload, "evil\r\n.mp4")
  end

  test "upload_file and upload_file_replayable reject blank fld_id before calling upload server" do
    client = TestFixtures.client_for(__MODULE__, "upload_key")

    assert {:error, %Error{type: :validation, field: "fld_id"}} =
             Upload.upload_file(client, ["data"], "video.mp4", fld_id: "   ")

    assert {:error, %Error{type: :validation, field: "fld_id"}} =
             Upload.upload_file_replayable(client, fn -> ["data"] end, "video.mp4", fld_id: "")
  end
end
