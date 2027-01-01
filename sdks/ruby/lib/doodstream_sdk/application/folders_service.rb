# frozen_string_literal: true

module DoodStreamSDK
  # Folder management operations (3 GET endpoints).
  class FolderService
    def initialize(transport, config)
      @transport = transport
      @config = config
    end

    # GET /folder/create (mutating: never retried on 5xx)
    def create(name, parent_id: nil)
      query = { "name" => Validation.require_non_empty(name, "name") }
      query["parent_id"] = Validation.require_non_empty(parent_id, "parent_id") unless parent_id.nil?

      resp = @transport.get("/folder/create", query, idempotent: false)
      env = Parsers.parse_envelope(resp, api_key: @config.api_key, max_retry_after: @config.retry_policy.max_retry_after)
      Parsers.parse_folder_create(env, api_key: @config.api_key)
    end

    # GET /folder/rename (mutating: never retried on 5xx)
    def rename(fld_id, name)
      query = {
        "fld_id" => Validation.require_non_empty(fld_id, "fld_id"),
        "name" => Validation.require_non_empty(name, "name")
      }

      resp = @transport.get("/folder/rename", query, idempotent: false)
      env = Parsers.parse_envelope(resp, api_key: @config.api_key, max_retry_after: @config.retry_policy.max_retry_after)
      Parsers.parse_bool_result(env, api_key: @config.api_key)
    end

    # GET /folder/list (idempotent read)
    def list(fld_id: "0", only_folders: nil)
      query = { "fld_id" => Validation.require_non_empty(fld_id, "fld_id") }
      unless only_folders.nil?
        query["only_folders"] = only_folders ? "1" : "0"
      end

      resp = @transport.get("/folder/list", query, idempotent: true)
      env = Parsers.parse_envelope(resp, api_key: @config.api_key, max_retry_after: @config.retry_policy.max_retry_after)
      Parsers.parse_folder_list(env, api_key: @config.api_key)
    end

    def inspect
      "#<DoodStreamSDK::FolderService base_url=#{@config.base_url.inspect} api_key=\"[REDACTED]\">"
    end

    alias_method :to_s, :inspect
  end
end
