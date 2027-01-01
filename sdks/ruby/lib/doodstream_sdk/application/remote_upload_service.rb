# frozen_string_literal: true

module DoodStreamSDK
  # Remote URL upload queuing, status checks, slot quotas, and queue maintenance actions (5 GET endpoints).
  class RemoteUploadService
    def initialize(transport, config)
      @transport = transport
      @config = config
    end

    # GET /upload/url (mutating: never retried on 5xx)
    def add(url, fld_id: nil, new_title: nil)
      query = { "url" => Validation.require_http_url(url, "url") }
      query["fld_id"] = Validation.require_non_empty(fld_id, "fld_id") unless fld_id.nil?
      query["new_title"] = new_title.to_s unless new_title.nil?

      resp = @transport.get("/upload/url", query, idempotent: false)
      env = Parsers.parse_envelope(resp, api_key: @config.api_key, max_retry_after: @config.retry_policy.max_retry_after)
      Parsers.parse_remote_upload_add(env, api_key: @config.api_key)
    end

    # GET /urlupload/list (idempotent read)
    def list
      resp = @transport.get("/urlupload/list", {}, idempotent: true)
      env = Parsers.parse_envelope(resp, api_key: @config.api_key, max_retry_after: @config.retry_policy.max_retry_after)
      Parsers.parse_remote_upload_list(env, api_key: @config.api_key)
    end

    # GET /urlupload/status (idempotent read)
    def status(file_code)
      query = { "file_code" => Validation.require_non_empty(file_code, "file_code") }
      resp = @transport.get("/urlupload/status", query, idempotent: true)
      env = Parsers.parse_envelope(resp, api_key: @config.api_key, max_retry_after: @config.retry_policy.max_retry_after)
      Parsers.parse_remote_upload_list(env, api_key: @config.api_key)
    end

    # GET /urlupload/slots (idempotent read)
    def slots
      resp = @transport.get("/urlupload/slots", {}, idempotent: true)
      env = Parsers.parse_envelope(resp, api_key: @config.api_key, max_retry_after: @config.retry_policy.max_retry_after)
      Parsers.parse_remote_upload_slots(env, api_key: @config.api_key)
    end

    # GET /urlupload/actions (mutating: never retried on 5xx)
    def perform_actions(restart_errors: nil, clear_errors: nil, clear_all: nil, delete_code: nil)
      query = {}
      query["restart_errors"] = flag_param(restart_errors) unless restart_errors.nil?
      query["clear_errors"] = flag_param(clear_errors) unless clear_errors.nil?
      query["clear_all"] = flag_param(clear_all) unless clear_all.nil?
      query["delete_code"] = Validation.require_non_empty(delete_code, "delete_code") unless delete_code.nil?

      resp = @transport.get("/urlupload/actions", query, idempotent: false)
      env = Parsers.parse_envelope(resp, api_key: @config.api_key, max_retry_after: @config.retry_policy.max_retry_after)
      Parsers.parse_remote_upload_action(env, api_key: @config.api_key)
    end

    def restart_errors
      perform_actions(restart_errors: true)
    end

    def clear_errors
      perform_actions(clear_errors: true)
    end

    def clear_all
      perform_actions(clear_all: true)
    end

    def delete_transfer(file_code)
      perform_actions(delete_code: file_code)
    end

    def inspect
      "#<DoodStreamSDK::RemoteUploadService base_url=#{@config.base_url.inspect} api_key=\"[REDACTED]\">"
    end

    alias_method :to_s, :inspect

    private

    def flag_param(value)
      return "1" if value == true || value == 1
      return "0" if value == false || value == 0

      raise ValidationError.new("Action flag must be boolean or 0/1.", field: "action_flag")
    end
  end
end
