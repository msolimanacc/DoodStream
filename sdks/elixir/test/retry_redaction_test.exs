defmodule DoodStreamSDK.RetryRedactionTest do
  use ExUnit.Case, async: true

  alias DoodStreamSDK.Account
  alias DoodStreamSDK.Domain.RawResponse
  alias DoodStreamSDK.Error
  alias DoodStreamSDK.Files
  alias DoodStreamSDK.Folders
  alias DoodStreamSDK.Infrastructure.Redact
  alias DoodStreamSDK.Infrastructure.ReqTransport
  alias DoodStreamSDK.Infrastructure.RetryTransport
  alias DoodStreamSDK.RemoteUpload
  alias DoodStreamSDK.TestFixtures
  alias DoodStreamSDK.Upload

  defmodule CountingTransport do
    @behaviour DoodStreamSDK.Domain.HttpTransport

    @impl true
    def get(agent, _path, _query, _opts) do
      Agent.update(agent, &(&1 + 1))
      {:ok, %RawResponse{status: 500, body: ~s({"msg":"err","status":500})}}
    end

    @impl true
    def post_multipart(agent, _url, _fields, _upload, _opts) do
      Agent.update(agent, &(&1 + 1))
      {:ok, %RawResponse{status: 500, body: ~s({"msg":"err","status":500})}}
    end
  end

  setup {Req.Test, :verify_on_exit!}

  test "all 13 idempotent read GETs retry on HTTP 503" do
    read_calls = [
      {&Account.info/1, TestFixtures.read!("account_info.json")},
      {fn c -> Account.stats(c) end, TestFixtures.read!("account_stats.json")},
      {fn c -> Account.dmca_list(c) end, TestFixtures.read!("dmca_list.json")},
      {&Upload.server/1, TestFixtures.read!("upload_server.json")},
      {&RemoteUpload.list/1, TestFixtures.read!("remote_upload_list.json")},
      {fn c -> RemoteUpload.status(c, "abc") end, TestFixtures.read!("remote_upload_status.json")},
      {&RemoteUpload.slots/1, TestFixtures.read!("remote_upload_slots.json")},
      {fn c -> Folders.list(c) end, TestFixtures.read!("folder_list.json")},
      {fn c -> Files.list(c) end, TestFixtures.read!("file_list.json")},
      {fn c -> Files.check(c, "xxx") end, TestFixtures.read!("file_check.json")},
      {fn c -> Files.info(c, "xxx") end, TestFixtures.read!("file_info.json")},
      {fn c -> Files.images(c, "xxx") end, TestFixtures.read!("file_image.json")},
      {fn c -> Files.search(c, "q") end, TestFixtures.read!("search_videos.json")}
    ]

    for {call, ok_body} <- read_calls do
      {:ok, counter} = Agent.start_link(fn -> 0 end)

      Req.Test.expect(__MODULE__, 2, fn conn ->
        attempt = Agent.get_and_update(counter, fn n -> {n, n + 1} end)

        if attempt == 0 do
          TestFixtures.text_resp(conn, 503, "Service Unavailable")
        else
          TestFixtures.json_resp(conn, 200, ok_body)
        end
      end)

      client = TestFixtures.client_for(__MODULE__, "test_secret_key", retry_policy: [max_retries: 2])
      assert {:ok, _result} = call.(client)
      assert Agent.get(counter, & &1) == 2
      Agent.stop(counter)
    end
  end

  test "all 7 mutating GETs NEVER retry on HTTP 503, but DO retry on 429" do
    mutating_calls = [
      {fn c -> Folders.create(c, "name") end, TestFixtures.read!("folder_create.json")},
      {fn c -> Folders.rename(c, "1", "new") end, TestFixtures.read!("folder_rename.json")},
      {fn c -> Files.rename(c, "xxx", "new") end, TestFixtures.read!("file_rename.json")},
      {fn c -> Files.move(c, "xxx", "0") end, TestFixtures.read!("file_move.json")},
      {fn c -> Upload.clone_file(c, "xxx") end, TestFixtures.read!("file_clone.json")},
      {fn c -> RemoteUpload.add(c, "https://example.com/v.mp4") end, TestFixtures.read!("remote_upload_add.json")},
      {&RemoteUpload.restart_errors/1, TestFixtures.read!("remote_upload_actions.json")}
    ]

    client = TestFixtures.client_for(__MODULE__, "test_secret_key", retry_policy: [max_retries: 2])

    for {call, ok_body} <- mutating_calls do
      # 503 must NOT retry
      Req.Test.expect(__MODULE__, 1, fn conn ->
        TestFixtures.text_resp(conn, 503, "Service Unavailable")
      end)

      assert {:error, %Error{type: :api, http_status: 503}} = call.(client)

      # 429 MUST retry
      {:ok, counter} = Agent.start_link(fn -> 0 end)

      Req.Test.expect(__MODULE__, 2, fn conn ->
        attempt = Agent.get_and_update(counter, fn n -> {n, n + 1} end)

        if attempt == 0 do
          TestFixtures.json_resp(conn, 429, TestFixtures.read!("error_rate_limit_429_string_status.json"), [
            {"retry-after", "0"}
          ])
        else
          TestFixtures.json_resp(conn, 200, ok_body)
        end
      end)

      assert {:ok, _result} = call.(client)
      assert Agent.get(counter, & &1) == 2
      Agent.stop(counter)
    end
  end

  test "envelope status 429 inside HTTP 500 triggers retry and rate_limit classification" do
    client = TestFixtures.client_for(__MODULE__, "test_secret_key", retry_policy: [max_retries: 1])
    {:ok, counter} = Agent.start_link(fn -> 0 end)

    Req.Test.expect(__MODULE__, 2, fn conn ->
      Agent.update(counter, &(&1 + 1))
      TestFixtures.json_resp(conn, 500, ~s({"msg":"Too Many Requests","status":"429"}), [{"retry-after", "1"}])
    end)

    assert {:error, %Error{type: :rate_limit, status: 429, retry_after: 1_000}} = Account.info(client)
    assert Agent.get(counter, & &1) == 2
    Agent.stop(counter)
  end

  test "rate_limiter is invoked once per attempt inside RetryTransport with custom transport" do
    {:ok, transport_calls} = Agent.start_link(fn -> 0 end)
    {:ok, limiter_calls} = Agent.start_link(fn -> 0 end)

    client =
      DoodStreamSDK.new("test_secret_key",
        transport: {CountingTransport, transport_calls},
        rate_limiter: fn -> Agent.update(limiter_calls, &(&1 + 1)) end,
        retry_policy: [max_retries: 2],
        sleep_fn: fn _ms -> :ok end
      )

    assert {:error, %Error{type: :api, status: 500}} = Account.info(client)
    assert Agent.get(transport_calls, & &1) == 3
    assert Agent.get(limiter_calls, & &1) == 3
    Agent.stop(transport_calls)
    Agent.stop(limiter_calls)
  end

  test "Retry-After guards NaN, Inf, -Inf, negative, overflow, and non-ASCII dates" do
    max_ms = 60_000

    assert RetryTransport.parse_retry_after("NaN", max_ms) == nil
    assert RetryTransport.parse_retry_after("nan", max_ms) == nil
    assert RetryTransport.parse_retry_after("Inf", max_ms) == nil
    assert RetryTransport.parse_retry_after("-Inf", max_ms) == nil
    assert RetryTransport.parse_retry_after("-5", max_ms) == nil
    assert RetryTransport.parse_retry_after("-1e9999", max_ms) == nil
    assert RetryTransport.parse_retry_after("1e9999", max_ms) == max_ms
    assert RetryTransport.parse_retry_after("1e-9999", max_ms) == 0
    assert RetryTransport.parse_retry_after("999999999999", max_ms) == max_ms
    assert RetryTransport.parse_retry_after("60", max_ms) == max_ms
    assert RetryTransport.parse_retry_after("2.5", max_ms) == 2_500
    assert RetryTransport.parse_retry_after(".5", max_ms) == 500
    assert RetryTransport.parse_retry_after("Wed, 21 Oct 2015 07:28:00 GMT", max_ms) == 0
    assert RetryTransport.parse_retry_after("Sun Nov  6 08:49:37 1994", max_ms) == 0
    assert RetryTransport.parse_retry_after("Mär, 21 Okt 2099 07:28:00 GMT", max_ms) == nil

    # Configured max_retry_after_ms propagates onto %DoodStreamSDK.Error{retry_after: ...}
    client =
      TestFixtures.client_for(__MODULE__, "test_secret_key",
        retry_policy: [max_retries: 0, max_retry_after_ms: 4_000]
      )

    Req.Test.expect(__MODULE__, fn conn ->
      TestFixtures.json_resp(conn, 429, TestFixtures.read!("error_rate_limit_429_string_status.json"), [
        {"retry-after", "120"}
      ])
    end)

    assert {:error, %Error{type: :rate_limit, retry_after: 4_000}} = Account.info(client)
  end

  test "Inspect redacts api_key across Config, Client, ReqTransport, and RetryTransport" do
    secret = "super_sensitive_api_key_999"
    client = TestFixtures.client_for(__MODULE__, secret)
    req_transport = ReqTransport.new(client.config)
    {_mod, retry_transport} = client.transport

    for term <- [client.config, client, req_transport, retry_transport] do
      rendered = inspect(term)
      refute String.contains?(rendered, secret)
      assert String.contains?(rendered, "[REDACTED]")
    end
  end

  test "Redact.redact_api_key and create_snippet preserve delimiters and redact before truncating" do
    secret = "abc+secret/123"
    encoded = URI.encode_www_form(secret)

    assert Redact.redact_api_key("url?#{secret}&foo=bar", secret) == "url?[REDACTED]&foo=bar"
    assert Redact.redact_api_key("url?key=#{encoded}&x=1", secret) == "url?key=[REDACTED]&x=1"
    assert Redact.redact_api_key("https://doodapi.co/api/file/list?page=1&per_page=20", secret) ==
             "https://doodapi.co/api/file/list?page=1&per_page=20"
    assert Redact.redact_api_key("https://doodapi.co/api/account/info?api_key=other&x=1", secret) ==
             "https://doodapi.co/api/account/info?api_key=[REDACTED]&x=1"
    assert Redact.redact_api_key("https://up.example/upload?MYKEY&x=1", "MYKEY") ==
             "https://up.example/upload?[REDACTED]&x=1"
    assert Redact.redact_api_key("https://up.example/upload?MYKEY", "MYKEY") ==
             "https://up.example/upload?[REDACTED]"
    assert Redact.redact_api_key(~s({"api_key":"#{secret}","ok":true}), secret) == ~s({"api_key":"[REDACTED]","ok":true})
    assert Redact.redact_api_key(~s({"key":"other_val"}), secret) == ~s({"key":"[REDACTED]"})

    long = "#{String.duplicate("a", 290)}#{secret}trailing"
    snippet = Redact.create_snippet(long, secret, 300)
    refute String.contains?(snippet, secret)
    assert String.contains?(snippet, "[REDACTED]")
  end

  test "Req.TransportError is wrapped as :network error without exposing raw secrets" do
    Req.Test.expect(__MODULE__, fn conn ->
      Req.Test.transport_error(conn, :timeout)
    end)

    client = TestFixtures.client_for(__MODULE__, "secret_xyz", retry_policy: [max_retries: 0])
    assert {:error, %Error{type: :network, is_timeout: true} = err} = Account.info(client)
    refute String.contains?(err.message, "secret_xyz")
  end
end
