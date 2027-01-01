# frozen_string_literal: true

module DoodStreamSDK
  # File listing, inspection, image, mutation, and search operations (7 GET endpoints).
  class FileService
    def initialize(transport, config)
      @transport = transport
      @config = config
    end

    # GET /file/list (idempotent read)
    def list(page: nil, per_page: nil, fld_id: nil, created: nil)
      query = {}
      query["page"] = Validation.require_positive_int(page, "page").to_s unless page.nil?
      query["per_page"] = Validation.require_per_page(per_page, "per_page").to_s unless per_page.nil?
      query["fld_id"] = Validation.require_non_empty(fld_id, "fld_id") unless fld_id.nil?
      query["created"] = Validation.validate_created_filter(created) unless created.nil?

      resp = @transport.get("/file/list", query, idempotent: true)
      env = Parsers.parse_envelope(resp, api_key: @config.api_key, max_retry_after: @config.retry_policy.max_retry_after)
      Parsers.parse_file_list_page(env, api_key: @config.api_key)
    end

    # GET /file/check (idempotent read)
    def check(file_codes)
      query = { "file_code" => Validation.join_file_codes(file_codes) }
      resp = @transport.get("/file/check", query, idempotent: true)
      env = Parsers.parse_envelope(resp, api_key: @config.api_key, max_retry_after: @config.retry_policy.max_retry_after)
      Parsers.parse_file_check(env, api_key: @config.api_key)
    end

    # GET /file/info (idempotent read)
    def info(file_codes)
      query = { "file_code" => Validation.join_file_codes(file_codes) }
      resp = @transport.get("/file/info", query, idempotent: true)
      env = Parsers.parse_envelope(resp, api_key: @config.api_key, max_retry_after: @config.retry_policy.max_retry_after)
      Parsers.parse_file_info(env, api_key: @config.api_key)
    end

    # GET /file/image (idempotent read)
    def images(file_codes)
      query = { "file_code" => Validation.join_file_codes(file_codes) }
      resp = @transport.get("/file/image", query, idempotent: true)
      env = Parsers.parse_envelope(resp, api_key: @config.api_key, max_retry_after: @config.retry_policy.max_retry_after)
      Parsers.parse_file_images(env, api_key: @config.api_key)
    end

    # GET /file/rename (mutating: never retried on 5xx)
    def rename(file_code, title)
      query = {
        "file_code" => Validation.require_non_empty(file_code, "file_code"),
        "title" => Validation.require_non_empty(title, "title")
      }
      resp = @transport.get("/file/rename", query, idempotent: false)
      env = Parsers.parse_envelope(resp, api_key: @config.api_key, max_retry_after: @config.retry_policy.max_retry_after)
      Parsers.parse_bool_result(env, api_key: @config.api_key)
    end

    # GET /file/move (mutating: never retried on 5xx)
    def move(file_code, fld_id)
      query = {
        "file_code" => Validation.require_non_empty(file_code, "file_code"),
        "fld_id" => Validation.require_non_empty(fld_id, "fld_id")
      }
      resp = @transport.get("/file/move", query, idempotent: false)
      env = Parsers.parse_envelope(resp, api_key: @config.api_key, max_retry_after: @config.retry_policy.max_retry_after)
      Parsers.parse_bool_result(env, api_key: @config.api_key)
    end

    # GET /search/videos (idempotent read)
    def search(search_term)
      query = { "search_term" => Validation.require_non_empty(search_term, "search_term") }
      resp = @transport.get("/search/videos", query, idempotent: true)
      env = Parsers.parse_envelope(resp, api_key: @config.api_key, max_retry_after: @config.retry_policy.max_retry_after)
      Parsers.parse_search_videos(env, api_key: @config.api_key)
    end

    def inspect
      "#<DoodStreamSDK::FileService base_url=#{@config.base_url.inspect} api_key=\"[REDACTED]\">"
    end

    alias_method :to_s, :inspect
  end
end
