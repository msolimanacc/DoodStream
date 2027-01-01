# frozen_string_literal: true

require "faraday"
require "faraday/multipart"
require "securerandom"
require "stringio"
require "uri"

module DoodStreamSDK
  # Faraday-based HTTP transport.
  #
  # Redirect-following middleware is intentionally NOT enabled so 307/308 responses on
  # non-replayable streaming POST uploads cannot silently replay a consumed IO.
  class HttpTransport < HttpTransportPort
    # Multipart parameter wrapper that sanitizes header values and escapes `\` before `"`.
    class SanitizedFilePart
      attr_reader :filename, :content_type, :io, :length

      def initialize(io, filename:, content_type:, length:)
        @io = io
        @filename = Redact.escape_multipart_filename(filename)
        @content_type = Redact.sanitize_content_type(content_type)
        @length = length
      end

      def to_part(boundary, key)
        if @length
          part_io = Faraday::Multipart::FilePart.new(@io, @content_type, @filename)
          safe_part = HeaderSanitizingFilePart.new(boundary, key, part_io, @filename, @content_type, @length)
          safe_part
        else
          HeaderSanitizingFilePart.new(boundary, key, @io, @filename, @content_type, nil)
        end
      end
    end

    # Adapts IO-like objects (such as StringIO) that do not implement #to_io for CompositeReadIO.
    class PartIoAdapter
      def initialize(io)
        @io = io
      end

      def to_io
        @io
      end
    end

    # Builds a multipart file part with escaped filename and sanitized Content-Type.
    # Supports both known-length (Content-Length) and unknown-length (chunked) streaming IOs.
    class HeaderSanitizingFilePart
      def initialize(boundary, name, io, escaped_filename, sanitized_content_type, file_length)
        content_len_line = file_length.nil? ? "" : "Content-Length: #{file_length}\r\n"
        @head = +"--#{boundary}\r\n"
        @head << "Content-Disposition: form-data; name=\"#{name}\"; filename=\"#{escaped_filename}\"\r\n"
        @head << content_len_line
        @head << "Content-Type: #{sanitized_content_type}\r\n"
        @head << "Content-Transfer-Encoding: binary\r\n"
        @head << "\r\n"
        @foot = "\r\n"
        @length = file_length.nil? ? nil : (@head.bytesize + file_length + @foot.bytesize)
        @io = Faraday::Multipart::CompositeReadIO.new(
          PartIoAdapter.new(StringIO.new(@head)),
          PartIoAdapter.new(io),
          PartIoAdapter.new(StringIO.new(@foot))
        )
      end

      attr_reader :length

      def to_io
        @io
      end
    end

    def initialize(config)
      @base_url = config.base_url
      @api_key = config.api_key
      @timeout = config.timeout
      @upload_timeout = config.upload_timeout

      # Intentionally no follow-redirects middleware: 307/308 must not replay consumed POST IOs.
      @api_conn = Faraday.new(url: @base_url) do |f|
        f.options.timeout = @timeout
        f.options.open_timeout = @timeout
        f.adapter Faraday.default_adapter
      end

      @upload_conn = Faraday.new do |f|
        f.request :multipart
        f.options.timeout = @upload_timeout
        f.options.open_timeout = @timeout
        f.adapter Faraday.default_adapter
      end
    end

    def get(path, query, idempotent:) # rubocop:disable Lint/UnusedMethodArgument
      normalized_path = path.start_with?("/") ? path : "/#{path}"
      url = "#{@base_url}#{normalized_path}"
      params = query.merge("key" => @api_key)

      resp = @api_conn.get(url, params)
      HttpResponse.new(status: resp.status, body: resp.body, headers: resp.headers)
    rescue Faraday::TimeoutError => e
      raise NetworkError.new("Request timed out: #{Redact.redact_api_key(e.message, @api_key)}", is_timeout: true), cause: nil
    rescue Faraday::Error => e
      raise NetworkError.new("Network error: #{Redact.redact_api_key(e.message, @api_key)}", is_timeout: false), cause: nil
    end

    def post_multipart(absolute_url, fields, upload)
      io = upload.replayable ? upload.source.call : upload.source
      begin
        post_io(absolute_url, fields, upload, io)
      ensure
        if upload.replayable && io && !io.closed?
          io.close
        end
      end
    rescue Faraday::TimeoutError => e
      raise NetworkError.new("Upload timed out: #{Redact.redact_api_key(e.message, @api_key)}", is_timeout: true), cause: nil
    rescue Faraday::Error => e
      raise NetworkError.new("Upload network error: #{Redact.redact_api_key(e.message, @api_key)}", is_timeout: false), cause: nil
    end

    def inspect
      "#<DoodStreamSDK::HttpTransport base_url=#{@base_url.inspect} timeout=#{@timeout.inspect} " \
        "upload_timeout=#{@upload_timeout.inspect} api_key=\"[REDACTED]\">"
    end

    alias_method :to_s, :inspect

    private

    def post_io(absolute_url, fields, upload, io)
      sanitized_fields = {}
      fields.each do |k, v|
        sanitized_fields[k.to_s] = Redact.sanitize_form_value(v)
      end

      content_length = detect_io_length(io)
      if content_length
        file_part = SanitizedFilePart.new(
          io,
          filename: upload.filename,
          content_type: upload.content_type,
          length: content_length
        )
        payload = sanitized_fields.merge("file" => file_part)
        resp = @upload_conn.post(absolute_url, payload)
      else
        # Unknown-length non-seekable IO (e.g. IO.pipe): build streaming multipart body
        # without Content-Length and without buffering the entire stream into RAM.
        boundary = "-----------DoodStreamMultipart-#{SecureRandom.hex}"
        parts = []
        sanitized_fields.each do |k, v|
          parts << Faraday::Multipart::Parts::ParamPart.new(boundary, k, v)
        end
        parts << HeaderSanitizingFilePart.new(
          boundary,
          "file",
          io,
          Redact.escape_multipart_filename(upload.filename),
          Redact.sanitize_content_type(upload.content_type),
          nil
        )
        parts << Faraday::Multipart::Parts::EpiloguePart.new(boundary)
        stream = Faraday::Multipart::CompositeReadIO.new(parts)

        resp = @upload_conn.post(absolute_url) do |req|
          req.headers["Content-Type"] = "multipart/form-data; boundary=#{boundary}"
          req.headers["Transfer-Encoding"] = "chunked"
          req.body = stream
        end
      end

      HttpResponse.new(status: resp.status, body: resp.body, headers: resp.headers)
    end

    def detect_io_length(io)
      if io.respond_to?(:stat)
        stat = io.stat
        return remaining_bytes(io, stat.size) if stat.file? && stat.size.is_a?(Integer)
      end
      if io.respond_to?(:size)
        size = io.size
        return remaining_bytes(io, size) if size.is_a?(Integer)
      end
      if io.respond_to?(:length)
        length = io.length
        return remaining_bytes(io, length) if length.is_a?(Integer)
      end

      nil
    rescue Errno::ESPIPE, IOError, NotImplementedError, SystemCallError
      nil
    end

    def remaining_bytes(io, total)
      offset = io.respond_to?(:pos) ? io.pos : 0
      offset = 0 unless offset.is_a?(Integer)
      [total - offset, 0].max
    end
  end
end
