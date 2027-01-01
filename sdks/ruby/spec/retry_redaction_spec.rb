# frozen_string_literal: true

require_relative "spec_helper"
require "time"

RSpec.describe "DoodStreamSDK Retry Matrix, Retry-After, RateLimiter & Redaction" do
  let(:api_key) { "SUPER_SECRET_KEY_xyz+abc/def" }
  let(:base_url) { "https://doodapi.co/api" }
  let(:recorded_sleeps) { [] }

  def build_client(max_retries: 2, max_retry_after: 10.0, rate_limiter: nil, transport: nil)
    DoodStreamSDK::Client.new(
      api_key: api_key,
      base_url: base_url,
      max_retries: max_retries,
      base_delay: 0.01,
      max_delay: 1.0,
      max_retry_after: max_retry_after,
      jitter: 0.0,
      rate_limiter: rate_limiter,
      transport: transport,
      sleep_fn: ->(secs) { recorded_sleeps << secs },
      rng_fn: -> { 0.5 }
    )
  end

  def read_operations
    [
      ["/account/info", read_fixture("account_info.json"), ->(c) { c.account.info }],
      ["/account/stats", read_fixture("account_stats.json"), ->(c) { c.account.stats }],
      ["/dmca/list", read_fixture("dmca_list.json"), ->(c) { c.account.dmca_list }],
      ["/upload/server", read_fixture("upload_server.json"), ->(c) { c.upload.server }],
      ["/urlupload/list", read_fixture("remote_upload_list.json"), ->(c) { c.remote_upload.list }],
      ["/urlupload/status", read_fixture("remote_upload_status.json"), ->(c) { c.remote_upload.status("abc") }],
      ["/urlupload/slots", read_fixture("remote_upload_slots.json"), ->(c) { c.remote_upload.slots }],
      ["/folder/list", read_fixture("folder_list.json"), ->(c) { c.folders.list }],
      ["/file/list", read_fixture("file_list.json"), ->(c) { c.files.list }],
      ["/file/check", read_fixture("file_check.json"), ->(c) { c.files.check("abc") }],
      ["/file/info", read_fixture("file_info.json"), ->(c) { c.files.info("abc") }],
      ["/file/image", read_fixture("file_image.json"), ->(c) { c.files.images("abc") }],
      ["/search/videos", read_fixture("search_videos.json"), ->(c) { c.files.search("cat") }]
    ]
  end

  def mutating_operations
    [
      ["/folder/create", read_fixture("folder_create.json"), ->(c) { c.folders.create("F") }],
      ["/folder/rename", read_fixture("folder_rename.json"), ->(c) { c.folders.rename("1", "F2") }],
      ["/file/rename", read_fixture("file_rename.json"), ->(c) { c.files.rename("abc", "T") }],
      ["/file/move", read_fixture("file_move.json"), ->(c) { c.files.move("abc", "0") }],
      ["/file/clone", read_fixture("file_clone.json"), ->(c) { c.upload.clone_file("abc") }],
      ["/upload/url", read_fixture("remote_upload_add.json"), ->(c) { c.remote_upload.add("https://example.com/v.mp4") }],
      ["/urlupload/actions", read_fixture("remote_upload_actions.json"), ->(c) { c.remote_upload.restart_errors }]
    ]
  end

  describe "503 idempotency retry matrix" do
    it "retries all 13 idempotent read GETs on HTTP 503" do
      read_operations.each do |path, ok_body, call|
        WebMock.reset!
        stub = stub_request(:get, "#{base_url}#{path}")
               .with(query: hash_including("key" => api_key))
               .to_return(
                 { status: 503, body: "<html>503</html>" },
                 { status: 200, body: ok_body, headers: { "Content-Type" => "application/json" } }
               )

        call.call(build_client)
        expect(stub).to have_been_requested.times(2), "Expected #{path} to retry 503"
      end
    end

    it "never retries any of the 7 mutating GETs on HTTP 503" do
      mutating_operations.each do |path, _ok_body, call|
        WebMock.reset!
        stub = stub_request(:get, "#{base_url}#{path}")
               .with(query: hash_including("key" => api_key))
               .to_return(status: 503, body: "<html>503</html>")

        expect { call.call(build_client) }.to raise_error(DoodStreamSDK::ApiError)
        expect(stub).to have_been_requested.once, "Expected mutating #{path} NOT to retry 503"
      end
    end
  end

  describe "429 retry across all 20 GETs and non-2xx envelope 429" do
    it "retries all 20 GETs on HTTP 429 and on HTTP 500 with envelope status 429" do
      (read_operations + mutating_operations).each do |path, ok_body, call|
        WebMock.reset!
        stub = stub_request(:get, "#{base_url}#{path}")
               .with(query: hash_including("key" => api_key))
               .to_return(
                 { status: 500, body: JSON.generate(msg: "Too Many Requests", status: "429") },
                 { status: 200, body: ok_body, headers: { "Content-Type" => "application/json" } }
               )

        call.call(build_client)
        expect(stub).to have_been_requested.times(2), "Expected #{path} to retry envelope 429 on non-2xx"
      end
    end
  end

  describe "Retry-After guards and max_retry_after propagation" do
    it "guards against NaN, Inf, -Inf, negative, overflow, and non-ASCII HTTP dates" do
      max = 30.0
      expect(DoodStreamSDK::RetryTransport.parse_retry_after("NaN", max)).to be_nil
      expect(DoodStreamSDK::RetryTransport.parse_retry_after("Infinity", max)).to be_nil
      expect(DoodStreamSDK::RetryTransport.parse_retry_after("-Infinity", max)).to be_nil
      expect(DoodStreamSDK::RetryTransport.parse_retry_after("-5", max)).to be_nil
      expect(DoodStreamSDK::RetryTransport.parse_retry_after("1e308", max)).to eq(30.0)
      expect(DoodStreamSDK::RetryTransport.parse_retry_after("99999999999999999999999", max)).to eq(30.0)
      expect(DoodStreamSDK::RetryTransport.parse_retry_after("Sun, 21 Öct 2027 07:28:00 GMT", max)).to be_nil
      expect(DoodStreamSDK::RetryTransport.parse_retry_after("2.5", max)).to eq(2.5)
      expect(DoodStreamSDK::RetryTransport.parse_retry_after("45", max)).to eq(30.0)

      past_date = (Time.now.utc - 60).httpdate
      expect(DoodStreamSDK::RetryTransport.parse_retry_after(past_date, max)).to eq(0.0)
    end

    it "propagates configured max_retry_after to RateLimitError#retry_after" do
      stub_request(:get, "#{base_url}/account/info")
        .with(query: hash_including("key" => api_key))
        .to_return(status: 429, body: read_fixture("error_rate_limit_429_string_status.json"), headers: { "Retry-After" => "120" })

      client = build_client(max_retries: 0, max_retry_after: 12.0)
      expect { client.account.info }.to raise_error(DoodStreamSDK::RateLimitError) do |err|
        expect(err.retry_after).to eq(12.0)
      end
    end
  end

  describe "RateLimiter placement inside RetryTransport" do
    it "acquires once per attempt even with a custom HttpTransport" do
      acquires = 0
      limiter = Object.new
      limiter.define_singleton_method(:acquire) { acquires += 1 }

      attempts = 0
      custom_transport = Object.new
      custom_transport.define_singleton_method(:get) do |_path, _query, idempotent:|
        attempts += 1
        if attempts == 1
          DoodStreamSDK::HttpResponse.new(status: 429, body: '{"msg":"Too Many Requests","status":"429"}')
        else
          DoodStreamSDK::HttpResponse.new(
            status: 200,
            body: '{"msg":"OK","status":200,"server_time":"2026-01-01 00:00:00","result":[]}'
          )
        end
      end

      client = build_client(rate_limiter: limiter, transport: custom_transport)
      expect(client.files.search("hi")).to eq([])
      expect(attempts).to eq(2)
      expect(acquires).to eq(2)
    end
  end

  describe "API-key redaction" do
    it "redacts api_key in #inspect and #to_s across Config, Client, services, and transports" do
      client = build_client
      objects = [
        client.config,
        client,
        client.account,
        client.upload,
        client.remote_upload,
        client.folders,
        client.files,
        client.instance_variable_get(:@transport),
        client.instance_variable_get(:@transport).inner
      ]

      objects.each do |obj|
        expect(obj.inspect).not_to include(api_key), "#{obj.class}#inspect leaked api_key"
        expect(obj.to_s).not_to include(api_key), "#{obj.class}#to_s leaked api_key"
      end
    end

    it "redacts exact key, encoded key, JSON keys preserving closing quote, form keys, and bare ?key preserving &" do
      text = %Q(url=https://u.example/up?#{api_key}&foo=1 {"api_key":"#{api_key}","key":"other"} key=abc&x=1)
      redacted = DoodStreamSDK::Redact.redact_api_key(text, api_key)

      expect(redacted).not_to include(api_key)
      expect(redacted).not_to include("other")
      expect(redacted).to include("?[REDACTED]&foo=1")
      expect(redacted).to include('"api_key":"[REDACTED]"')
      expect(redacted).to include('"key":"[REDACTED]"')
      expect(redacted).to include("key=[REDACTED]&x=1")
    end

    it "redacts BEFORE truncating error snippets" do
      prefix = "a" * 290
      body = "#{prefix}#{api_key}zzzz"
      snippet = DoodStreamSDK::Redact.create_snippet(body, api_key, max_len: 300)
      expect(snippet).not_to include(api_key)
      expect(snippet).not_to include("SUPER_SECRET")
    end

    it "does not chain raw Faraday::Error containing api_key as exception cause" do
      allow_any_instance_of(Faraday::Connection).to receive(:get).and_raise(
        Faraday::ConnectionFailed.new("Failed connecting to #{base_url}/account/info?key=#{api_key}")
      )

      expect { build_client(max_retries: 0).account.info }.to raise_error(DoodStreamSDK::NetworkError) do |err|
        expect(err.message).not_to include(api_key)
        expect(err.cause).to be_nil
      end
    end
  end
end
