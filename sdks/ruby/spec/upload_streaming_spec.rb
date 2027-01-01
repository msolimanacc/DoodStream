# frozen_string_literal: true

require_relative "spec_helper"
require "tempfile"

RSpec.describe "DoodStreamSDK Streaming Uploads & Multipart Safety" do
  let(:api_key) { "UPLOAD_SECRET_KEY_999" }
  let(:upload_url) { "https://cdn01.cloudatacdn.com/upload/01" }
  let(:recorded_sleeps) { [] }
  let(:client) do
    DoodStreamSDK::Client.new(
      api_key: api_key,
      max_retries: 2,
      base_delay: 0.01,
      jitter: 0.0,
      sleep_fn: ->(s) { recorded_sleeps << s }
    )
  end

  it "streams upload_file_from_path, retries on 429 reusing upload_server_url, and closes every handle" do
    file = Tempfile.new(["sample", ".mp4"])
    file.binmode
    file.write("hello-streaming-video")
    file.flush

    opened_handles = []
    allow(File).to receive(:open).and_wrap_original do |orig, path, *args, &block|
      io = orig.call(path, *args, &block)
      opened_handles << io if path == file.path && !block
      io
    end

    stub = stub_request(:post, "#{upload_url}?#{api_key}")
           .to_return(
             { status: 429, body: read_fixture("error_rate_limit_429_string_status.json") },
             { status: 200, body: read_fixture("upload_local_file.json"), headers: { "Content-Type" => "application/json" } }
           )

    uploaded = client.upload.upload_file_from_path(file.path, upload_server_url: upload_url, fld_id: "7")
    expect(uploaded.file_code).to eq("xxx")
    expect(stub).to have_been_requested.times(2)
    expect(opened_handles.length).to eq(2)
    expect(opened_handles).to all(be_closed)
  ensure
    file&.close!
  end

  it "never retries upload_file_from_path on HTTP 503" do
    file = Tempfile.new(["sample503", ".mp4"])
    file.write("payload")
    file.flush

    stub = stub_request(:post, "#{upload_url}?#{api_key}")
           .to_return(status: 503, body: "<html>503</html>")

    expect do
      client.upload.upload_file_from_path(file.path, upload_server_url: upload_url)
    end.to raise_error(DoodStreamSDK::ApiError)
    expect(stub).to have_been_requested.once
  ensure
    file&.close!
  end

  it "streams non-seekable IO.pipe chunked without buffering or retrying on 429 and sanitizes headers" do
    read_io, write_io = IO.pipe
    writer = Thread.new do
      write_io.write("piped-video-bytes")
      write_io.close
    end

    captured_body = nil
    captured_headers = nil
    stub = stub_request(:post, "#{upload_url}?#{api_key}")
           .to_return do |request|
             captured_body = request.body.to_s
             captured_headers = request.headers.transform_keys(&:downcase)
             { status: 429, body: read_fixture("error_rate_limit_429_string_status.json") }
           end

    expect do
      client.upload.upload_file(
        read_io,
        filename: "pipe\\bad\"name\r\n.mp4",
        content_type: "video/mp4\r\nX-Injected: yes",
        upload_server_url: upload_url
      )
    end.to raise_error(DoodStreamSDK::RateLimitError)

    expect(stub).to have_been_requested.once
    expect(captured_body).to include("piped-video-bytes")
    expect(captured_body).to include('filename="pipe\\\\bad\\"name.mp4"')
    expect(captured_body).not_to include("\r\nX-Injected")
    expect(captured_body).not_to include("\nX-Injected")
    expect(captured_body).to include("Content-Type: video/mp4X-Injected: yes")
    expect(captured_headers["transfer-encoding"]).to eq("chunked")
    expect(captured_headers["content-length"]).to be_nil
    writer.join
  ensure
    read_io.close unless read_io.closed?
    write_io.close unless write_io.closed?
  end

  it "falls back to chunked streaming when a custom stream returns nil for #size" do
    custom_stream = Class.new do
      def initialize(data)
        @io = StringIO.new(data)
      end

      def read(*args)
        @io.read(*args)
      end

      def size
        nil
      end

      def length
        nil
      end
    end.new("custom-nil-size-bytes")

    captured_body = nil
    captured_headers = nil
    stub = stub_request(:post, "#{upload_url}?#{api_key}")
           .to_return do |request|
             captured_body = request.body.to_s
             captured_headers = request.headers.transform_keys(&:downcase)
             { status: 200, body: read_fixture("upload_local_file.json"), headers: { "Content-Type" => "application/json" } }
           end

    uploaded = client.upload.upload_file(custom_stream, filename: "custom.mp4", upload_server_url: upload_url)
    expect(uploaded.file_code).to eq("xxx")
    expect(stub).to have_been_requested.once
    expect(captured_body).to include("custom-nil-size-bytes")
    expect(captured_headers["transfer-encoding"]).to eq("chunked")
    expect(captured_headers["content-length"]).to be_nil
  end

  it "retries upload_file_replayable factory on 429 reusing upload_server_url and closes every yielded IO" do
    handles = []
    factory = lambda do
      io = StringIO.new("replayable-bytes")
      handles << io
      io
    end

    stub = stub_request(:post, "#{upload_url}?#{api_key}")
           .to_return(
             { status: 429, body: read_fixture("error_rate_limit_429_string_status.json") },
             { status: 200, body: read_fixture("upload_local_file.json"), headers: { "Content-Type" => "application/json" } }
           )

    uploaded = client.upload.upload_file_replayable(factory, filename: "clip.mp4", upload_server_url: upload_url)
    expect(uploaded.file_code).to eq("xxx")
    expect(stub).to have_been_requested.times(2)
    expect(handles.length).to eq(2)
    expect(handles).to all(be_closed)
  end

  it "does not auto-follow 307 redirects on POST uploads" do
    stub = stub_request(:post, "#{upload_url}?#{api_key}")
           .to_return(status: 307, headers: { "Location" => "https://other.example/upload" }, body: "")

    expect do
      client.upload.upload_file(StringIO.new("abc"), filename: "x.mp4", upload_server_url: upload_url)
    end.to raise_error(DoodStreamSDK::ApiError) do |err|
      expect(err.http_status).to eq(307)
    end
    expect(stub).to have_been_requested.once
  end

  it "escapes backslashes before quotes and strips CR/LF/control chars in filename, Content-Type, and form fields" do
    captured_body = nil
    stub_request(:post, "#{upload_url}?#{api_key}")
      .to_return do |request|
        captured_body = request.body.to_s
        { status: 200, body: read_fixture("upload_local_file.json"), headers: { "Content-Type" => "application/json" } }
      end

    client.upload.upload_file(
      StringIO.new("bytes"),
      filename: "bad\\name\"evil\r\n.mp4",
      content_type: "video/mp4\r\nX-Injected: yes",
      fld_id: "12\r\n34",
      upload_server_url: upload_url
    )

    expect(captured_body).to include('filename="bad\\\\name\\"evil.mp4"')
    expect(captured_body).not_to include("\r\nX-Injected")
    expect(captured_body).not_to include("\nX-Injected")
    expect(captured_body).to include("Content-Type: video/mp4X-Injected: yes")
    expect(captured_body).not_to include("12\r\n34")
    expect(captured_body).to include("1234")
  end
end
