# frozen_string_literal: true

module DoodStreamSDK
  # Dynamic upload server discovery, streaming multipart local uploads, and server-side cloning.
  class UploadService
    def initialize(transport, config)
      @transport = transport
      @config = config
    end

    # GET /upload/server (idempotent read)
    def server
      resp = @transport.get("/upload/server", {}, idempotent: true)
      env = Parsers.parse_envelope(resp, api_key: @config.api_key, max_retry_after: @config.retry_policy.max_retry_after)
      Parsers.parse_upload_server(env, api_key: @config.api_key)
    end

    # Replayable streaming upload from a filesystem path.
    # Re-opens the file per retry attempt (closing the previous handle before reopening and in ensure)
    # and reuses the same upload_server_url on 429 retries.
    def upload_file_from_path(path, filename: nil, content_type: "application/octet-stream", fld_id: nil, upload_server_url: nil)
      file_path = Validation.require_non_empty(path, "path")
      unless File.file?(file_path) && File.readable?(file_path)
        raise ValidationError.new("path must reference a readable local file.", field: "path")
      end

      resolved_filename = filename.nil? ? File.basename(file_path) : Validation.require_non_empty(filename, "filename")
      factory = -> { File.open(file_path, "rb") }
      upload_file_replayable(
        factory,
        filename: resolved_filename,
        content_type: content_type,
        fld_id: fld_id,
        upload_server_url: upload_server_url
      )
    end

    # Non-replayable streaming upload from an open IO (e.g. IO.pipe).
    # Never buffered into RAM and never retried on 429.
    def upload_file(io, filename:, content_type: "application/octet-stream", fld_id: nil, upload_server_url: nil)
      unless io.respond_to?(:read)
        raise ValidationError.new("io must respond to #read.", field: "io")
      end

      resolved_filename = Validation.require_non_empty(filename, "filename")
      resolved_ct = content_type.nil? ? "application/octet-stream" : content_type.to_s
      target_url = resolve_upload_url(upload_server_url)
      fields = build_upload_fields(fld_id)
      upload = MultipartUpload.new(source: io, filename: resolved_filename, content_type: resolved_ct, replayable: false)

      resp = @transport.post_multipart(target_url, fields, upload)
      env = Parsers.parse_envelope(resp, api_key: @config.api_key, max_retry_after: @config.retry_policy.max_retry_after)
      Parsers.parse_uploaded_file(env, api_key: @config.api_key)
    end

    # Replayable streaming upload using a zero-arg callable factory (e.g. `-> { File.open(path, "rb") }`).
    # Retries on 429 reusing the same upload_server_url; closes every yielded IO in ensure.
    def upload_file_replayable(factory, filename:, content_type: "application/octet-stream", fld_id: nil, upload_server_url: nil)
      unless factory.respond_to?(:call)
        raise ValidationError.new("factory must be callable (e.g. -> { File.open(...) }).", field: "factory")
      end

      resolved_filename = Validation.require_non_empty(filename, "filename")
      resolved_ct = content_type.nil? ? "application/octet-stream" : content_type.to_s
      target_url = resolve_upload_url(upload_server_url)
      fields = build_upload_fields(fld_id)
      upload = MultipartUpload.new(source: factory, filename: resolved_filename, content_type: resolved_ct, replayable: true)

      resp = @transport.post_multipart(target_url, fields, upload)
      env = Parsers.parse_envelope(resp, api_key: @config.api_key, max_retry_after: @config.retry_policy.max_retry_after)
      Parsers.parse_uploaded_file(env, api_key: @config.api_key)
    end

    # GET /file/clone (mutating: never retried on 5xx)
    def clone_file(file_code, fld_id: nil)
      query = { "file_code" => Validation.require_non_empty(file_code, "file_code") }
      query["fld_id"] = Validation.require_non_empty(fld_id, "fld_id") unless fld_id.nil?

      resp = @transport.get("/file/clone", query, idempotent: false)
      env = Parsers.parse_envelope(resp, api_key: @config.api_key, max_retry_after: @config.retry_policy.max_retry_after)
      Parsers.parse_cloned_file(env, api_key: @config.api_key)
    end

    def inspect
      "#<DoodStreamSDK::UploadService base_url=#{@config.base_url.inspect} api_key=\"[REDACTED]\">"
    end

    alias_method :to_s, :inspect

    private

    def resolve_upload_url(upload_server_url)
      raw = upload_server_url.nil? ? server : Validation.require_http_url(upload_server_url, "upload_server_url")
      base = raw.sub(/\?\z/, "")
      if base.include?("?")
        "#{base}&#{@config.api_key}"
      else
        "#{base}?#{@config.api_key}"
      end
    end

    def build_upload_fields(fld_id)
      fields = { "api_key" => @config.api_key }
      fields["fld_id"] = fld_id.to_s unless fld_id.nil?
      fields
    end
  end
end
