# frozen_string_literal: true

require "json"

module DoodStreamSDK
  # Strict JSON envelope and domain model parsers enforcing Milestone 2 parity rules.
  module Parsers
    AUTH_FAILURE_PHRASES = [
      "invalid key",
      "invalid api key",
      "wrong auth"
    ].freeze

    STATUS_OVERRIDE_ALLOWLIST = [401, 403, 404, 429].freeze

    module_function

    # Extracts integer envelope `status` from a raw JSON response body, or nil if absent/invalid.
    def extract_envelope_status(body)
      return nil if body.nil? || body.empty?

      parsed = JSON.parse(body)
      return nil unless parsed.is_a?(Hash)

      parse_optional_status(parsed["status"])
    rescue JSON::ParserError, TypeError
      nil
    end

    # Validates HTTP status and JSON envelope, returning the parsed Hash envelope or raising
    # AuthenticationError, RateLimitError, NotFoundError, or ApiError.
    def parse_envelope(response, api_key:, max_retry_after: DEFAULT_MAX_RETRY_AFTER)
      http_status = response.status
      is_2xx = (200..299).cover?(http_status)
      snippet = Redact.create_snippet(response.body, api_key)

      parsed = begin
        JSON.parse(response.body)
      rescue JSON::ParserError, TypeError
        nil
      end

      unless parsed.is_a?(Hash)
        case http_status
        when 401, 403
          raise AuthenticationError.new(
            "DoodStream API returned non-JSON response (HTTP #{http_status}): #{snippet}",
            status: http_status,
            http_status: http_status,
            snippet: snippet
          )
        when 404
          raise NotFoundError.new(
            "DoodStream API returned non-JSON response (HTTP #{http_status}): #{snippet}",
            status: 404,
            http_status: http_status,
            snippet: snippet
          )
        when 429
          retry_after = RetryTransport.parse_retry_after(response.retry_after, max_retry_after)
          raise RateLimitError.new(
            "DoodStream API rate limited (HTTP #{http_status}): #{snippet}",
            status: 429,
            http_status: http_status,
            snippet: snippet,
            retry_after: retry_after
          )
        end

        raise ApiError.new(
          "DoodStream API returned non-JSON response (HTTP #{http_status}): #{snippet}",
          status: nil,
          http_status: http_status,
          snippet: snippet
        )
      end

      msg = parsed["msg"].is_a?(String) ? parsed["msg"] : nil
      server_time = parsed["server_time"].is_a?(String) ? parsed["server_time"] : nil
      raw_status = parsed["status"]
      env_status = parse_optional_status(raw_status)

      unless is_2xx
        effective_status = if env_status && STATUS_OVERRIDE_ALLOWLIST.include?(env_status)
                             env_status
                           else
                             http_status
                           end
        raise_mapped_error(
          effective_status: effective_status,
          http_status: http_status,
          msg: msg,
          server_time: server_time,
          snippet: snippet,
          api_key: api_key,
          retry_after_header: response.retry_after,
          max_retry_after: max_retry_after
        )
      end

      # HTTP 2xx requires valid status == 200 (integer or numeric string).
      if raw_status.nil?
        if auth_failure_message?(msg)
          safe_msg = Redact.redact_api_key(msg || "Authentication failed", api_key)
          raise AuthenticationError.new(
            "DoodStream authentication error: #{safe_msg}",
            status: 403,
            http_status: http_status,
            server_time: server_time,
            snippet: snippet,
            api_message: safe_msg
          )
        end

        raise ApiError.new(
          "DoodStream API envelope missing required status field (HTTP #{http_status}): #{snippet}",
          status: nil,
          http_status: http_status,
          server_time: server_time,
          snippet: snippet,
          api_message: msg ? Redact.redact_api_key(msg, api_key) : nil
        )
      end

      if env_status.nil?
        raise ApiError.new(
          "DoodStream API envelope has invalid status field (HTTP #{http_status}): #{snippet}",
          status: nil,
          http_status: http_status,
          server_time: server_time,
          snippet: snippet,
          api_message: msg ? Redact.redact_api_key(msg, api_key) : nil
        )
      end

      if env_status != 200
        raise_mapped_error(
          effective_status: env_status,
          http_status: http_status,
          msg: msg,
          server_time: server_time,
          snippet: snippet,
          api_key: api_key,
          retry_after_header: response.retry_after,
          max_retry_after: max_retry_after
        )
      end

      parsed
    end

    def auth_failure_message?(msg)
      return false unless msg.is_a?(String)

      lower = msg.downcase
      AUTH_FAILURE_PHRASES.any? { |phrase| lower.include?(phrase) }
    end

    def raise_mapped_error(effective_status:, http_status:, msg:, server_time:, snippet:, api_key:, retry_after_header:, max_retry_after:)
      safe_msg = msg ? Redact.redact_api_key(msg, api_key) : nil
      detail = safe_msg || snippet

      case effective_status
      when 401, 403
        raise AuthenticationError.new(
          "DoodStream authentication error (#{effective_status}): #{detail}",
          status: effective_status,
          http_status: http_status,
          server_time: server_time,
          snippet: snippet,
          api_message: safe_msg
        )
      when 429
        retry_after = RetryTransport.parse_retry_after(retry_after_header, max_retry_after)
        raise RateLimitError.new(
          "DoodStream rate limit exceeded (#{effective_status}): #{detail}",
          status: 429,
          http_status: http_status,
          server_time: server_time,
          snippet: snippet,
          api_message: safe_msg,
          retry_after: retry_after
        )
      when 404
        raise NotFoundError.new(
          "DoodStream resource not found (#{effective_status}): #{detail}",
          status: 404,
          http_status: http_status,
          server_time: server_time,
          snippet: snippet,
          api_message: safe_msg
        )
      else
        raise ApiError.new(
          "DoodStream API error (status=#{effective_status}, http=#{http_status}): #{detail}",
          status: effective_status,
          http_status: http_status,
          server_time: server_time,
          snippet: snippet,
          api_message: safe_msg
        )
      end
    end

    def parse_optional_status(value)
      return value if value.is_a?(Integer)
      return Integer(value.strip, 10) if value.is_a?(String) && value.strip.match?(/\A\d+\z/)

      nil
    end

    def parse_int64(value, field:, envelope:, api_key:)
      return value if value.is_a?(Integer)
      if value.is_a?(String)
        trimmed = value.strip
        return Integer(trimmed, 10) if trimmed.match?(/\A-?\d+\z/)
      end

      raise shape_error("Expected integer or numeric string for #{field}.", envelope: envelope, api_key: api_key)
    end

    def parse_bool(value, field:, envelope:, api_key:)
      return value if value == true || value == false
      return true if value == 1
      return false if value == 0

      if value.is_a?(String)
        lower = value.strip.downcase
        return true if %w[true 1].include?(lower)
        return false if %w[false 0].include?(lower)
      end

      raise shape_error("Expected boolean flag for #{field}.", envelope: envelope, api_key: api_key)
    end

    def require_string(hash, key, envelope:, api_key:, allow_empty: true)
      val = hash[key]
      if val.is_a?(String)
        return val if allow_empty || !val.empty?
      end
      raise shape_error("Expected string for #{key}.", envelope: envelope, api_key: api_key)
    end

    def require_hash(value, field:, envelope:, api_key:)
      return value if value.is_a?(Hash)

      raise shape_error("Expected object for #{field}.", envelope: envelope, api_key: api_key)
    end

    def require_array_or_nil(value, field:, envelope:, api_key:)
      return [] if value.nil?
      return value if value.is_a?(Array)

      raise shape_error("Expected array or null for #{field}.", envelope: envelope, api_key: api_key)
    end

    def first_present_string(hash, keys, envelope:, api_key:)
      keys.each do |key|
        val = hash[key]
        return val if val.is_a?(String)
      end
      raise shape_error("Expected string for one of #{keys.join('/')}.", envelope: envelope, api_key: api_key)
    end

    def nullable_timestamp(value)
      return nil if value.nil?
      return nil if value.is_a?(String) && value.empty?

      value.is_a?(String) ? value : value.to_s
    end

    def shape_error(message, envelope:, api_key:)
      snippet = Redact.create_snippet(JSON.generate(envelope), api_key)
      ApiError.new("#{message} Body: #{snippet}", status: parse_optional_status(envelope["status"]), snippet: snippet)
    end

    # --- Domain parsers ---

    def parse_account_info(envelope, api_key:)
      res = require_hash(envelope["result"], field: "result", envelope: envelope, api_key: api_key)

      raw_storage_left = res["storage_left"]
      if raw_storage_left.is_a?(String) && raw_storage_left.strip.downcase == "unlimited"
        storage_left = nil
        is_unlimited = true
      else
        storage_left = parse_int64(raw_storage_left, field: "storage_left", envelope: envelope, api_key: api_key)
        is_unlimited = false
      end

      raw_expire = res["premim_expire"]
      raw_expire = res["premium_expire"] if raw_expire.nil? || (raw_expire.is_a?(String) && raw_expire.empty?)

      AccountInfo.new(
        email: require_string(res, "email", envelope: envelope, api_key: api_key),
        balance: require_string(res, "balance", envelope: envelope, api_key: api_key),
        storage_used: parse_int64(res["storage_used"], field: "storage_used", envelope: envelope, api_key: api_key),
        storage_left: storage_left,
        is_storage_unlimited: is_unlimited,
        premium_expire: nullable_timestamp(raw_expire)
      )
    end

    def parse_account_stats(envelope, api_key:)
      raw = envelope["result"]
      return [].freeze if raw.nil?
      return [].freeze if raw.is_a?(Hash) && raw.empty?
      unless raw.is_a?(Array)
        raise shape_error("Expected array, null, or empty object for account/stats result.", envelope: envelope, api_key: api_key)
      end

      raw.map do |item|
        h = require_hash(item, field: "result[]", envelope: envelope, api_key: api_key)
        AccountStat.new(
          day: require_string(h, "day", envelope: envelope, api_key: api_key),
          views: parse_int64(h["views"], field: "views", envelope: envelope, api_key: api_key),
          downloads: parse_int64(h["downloads"], field: "downloads", envelope: envelope, api_key: api_key),
          profit_views: require_string(h, "profit_views", envelope: envelope, api_key: api_key),
          profit_total: require_string(h, "profit_total", envelope: envelope, api_key: api_key)
        )
      end.freeze
    end

    def parse_dmca_list(envelope, api_key:)
      items = require_array_or_nil(envelope["result"], field: "result", envelope: envelope, api_key: api_key)
      items.map do |item|
        h = require_hash(item, field: "result[]", envelope: envelope, api_key: api_key)
        DmcaItem.new(
          file_code: first_present_string(h, %w[file_code filecode], envelope: envelope, api_key: api_key),
          fld_id: first_present_string(h, %w[fld_id folder_id], envelope: envelope, api_key: api_key),
          protected_download: first_present_string(h, %w[protected_download protected_dl], envelope: envelope, api_key: api_key),
          protected_embed: require_string(h, "protected_embed", envelope: envelope, api_key: api_key),
          reported_on: require_string(h, "reported_on", envelope: envelope, api_key: api_key),
          disabled_on: require_string(h, "disabled_on", envelope: envelope, api_key: api_key)
        )
      end.freeze
    end

    def parse_upload_server(envelope, api_key:)
      require_string(envelope, "result", envelope: envelope, api_key: api_key, allow_empty: false)
    end

    def parse_uploaded_file(envelope, api_key:)
      items = require_array_or_nil(envelope["result"], field: "result", envelope: envelope, api_key: api_key)
      if items.empty?
        raise shape_error("Expected non-empty result array for upload response.", envelope: envelope, api_key: api_key)
      end

      h = require_hash(items.first, field: "result[0]", envelope: envelope, api_key: api_key)
      UploadedFile.new(
        file_code: first_present_string(h, %w[filecode file_code], envelope: envelope, api_key: api_key),
        title: require_string(h, "title", envelope: envelope, api_key: api_key),
        status: parse_int64(h["status"], field: "status", envelope: envelope, api_key: api_key),
        size: parse_int64(h["size"], field: "size", envelope: envelope, api_key: api_key),
        length: parse_int64(h["length"], field: "length", envelope: envelope, api_key: api_key),
        canplay: parse_bool(h["canplay"], field: "canplay", envelope: envelope, api_key: api_key),
        download_url: require_string(h, "download_url", envelope: envelope, api_key: api_key),
        single_img: require_string(h, "single_img", envelope: envelope, api_key: api_key),
        splash_img: require_string(h, "splash_img", envelope: envelope, api_key: api_key),
        protected_embed: require_string(h, "protected_embed", envelope: envelope, api_key: api_key),
        protected_download: first_present_string(h, %w[protected_dl protected_download], envelope: envelope, api_key: api_key),
        uploaded: require_string(h, "uploaded", envelope: envelope, api_key: api_key)
      )
    end

    def parse_cloned_file(envelope, api_key:)
      h = require_hash(envelope["result"], field: "result", envelope: envelope, api_key: api_key)
      ClonedFile.new(
        file_code: first_present_string(h, %w[filecode file_code], envelope: envelope, api_key: api_key),
        embed_url: require_string(h, "embed_url", envelope: envelope, api_key: api_key),
        download_url: require_string(h, "download_url", envelope: envelope, api_key: api_key),
        protected_embed: require_string(h, "protected_embed", envelope: envelope, api_key: api_key),
        protected_download: first_present_string(h, %w[protected_download protected_dl], envelope: envelope, api_key: api_key)
      )
    end

    def parse_remote_upload_add(envelope, api_key:)
      res = require_hash(envelope["result"], field: "result", envelope: envelope, api_key: api_key)
      RemoteUploadAddResult.new(
        file_code: first_present_string(res, %w[filecode file_code], envelope: envelope, api_key: api_key),
        new_title: envelope["new_title"].is_a?(String) ? envelope["new_title"] : "",
        total_slots: parse_int64(envelope["total_slots"], field: "total_slots", envelope: envelope, api_key: api_key),
        used_slots: parse_int64(envelope["used_slots"], field: "used_slots", envelope: envelope, api_key: api_key)
      )
    end

    def parse_remote_upload_list(envelope, api_key:)
      items = require_array_or_nil(envelope["result"], field: "result", envelope: envelope, api_key: api_key)
      items.map do |item|
        h = require_hash(item, field: "result[]", envelope: envelope, api_key: api_key)
        RemoteUploadItem.new(
          file_code: first_present_string(h, %w[file_code filecode], envelope: envelope, api_key: api_key),
          folder_id: first_present_string(h, %w[folder_id fld_id], envelope: envelope, api_key: api_key),
          remote_url: require_string(h, "remote_url", envelope: envelope, api_key: api_key),
          status: require_string(h, "status", envelope: envelope, api_key: api_key),
          bytes_downloaded: parse_int64(h["bytes_downloaded"], field: "bytes_downloaded", envelope: envelope, api_key: api_key),
          bytes_total: parse_int64(h["bytes_total"], field: "bytes_total", envelope: envelope, api_key: api_key),
          created: require_string(h, "created", envelope: envelope, api_key: api_key)
        )
      end.freeze
    end

    def parse_remote_upload_slots(envelope, api_key:)
      RemoteUploadSlots.new(
        total_slots: parse_int64(envelope["total_slots"], field: "total_slots", envelope: envelope, api_key: api_key),
        used_slots: parse_int64(envelope["used_slots"], field: "used_slots", envelope: envelope, api_key: api_key)
      )
    end

    def parse_remote_upload_action(envelope, api_key:)
      RemoteUploadActionResult.new(
        msg: require_string(envelope, "msg", envelope: envelope, api_key: api_key),
        status: parse_int64(envelope["status"], field: "status", envelope: envelope, api_key: api_key),
        server_time: nullable_timestamp(envelope["server_time"])
      )
    end

    def parse_folder_create(envelope, api_key:)
      res = require_hash(envelope["result"], field: "result", envelope: envelope, api_key: api_key)
      FolderCreateResult.new(
        fld_id: first_present_string(res, %w[fld_id folder_id], envelope: envelope, api_key: api_key)
      )
    end

    def parse_bool_result(envelope, api_key:)
      parse_bool(envelope["result"], field: "result", envelope: envelope, api_key: api_key)
    end

    def parse_file_list_item(item, envelope:, api_key:)
      h = require_hash(item, field: "files[]", envelope: envelope, api_key: api_key)
      FileListItem.new(
        file_code: first_present_string(h, %w[file_code filecode], envelope: envelope, api_key: api_key),
        title: require_string(h, "title", envelope: envelope, api_key: api_key),
        fld_id: first_present_string(h, %w[fld_id folder_id], envelope: envelope, api_key: api_key),
        download_url: require_string(h, "download_url", envelope: envelope, api_key: api_key),
        single_img: require_string(h, "single_img", envelope: envelope, api_key: api_key),
        canplay: parse_bool(h["canplay"], field: "canplay", envelope: envelope, api_key: api_key),
        length: parse_int64(h["length"], field: "length", envelope: envelope, api_key: api_key),
        views: parse_int64(h["views"], field: "views", envelope: envelope, api_key: api_key),
        uploaded: require_string(h, "uploaded", envelope: envelope, api_key: api_key),
        is_public: parse_bool(h["public"], field: "public", envelope: envelope, api_key: api_key)
      )
    end

    def parse_folder_list(envelope, api_key:)
      res = require_hash(envelope["result"], field: "result", envelope: envelope, api_key: api_key)
      raw_folders = require_array_or_nil(res["folders"], field: "result.folders", envelope: envelope, api_key: api_key)
      raw_files = require_array_or_nil(res["files"], field: "result.files", envelope: envelope, api_key: api_key)

      folders = raw_folders.map do |item|
        h = require_hash(item, field: "folders[]", envelope: envelope, api_key: api_key)
        FolderItem.new(
          name: require_string(h, "name", envelope: envelope, api_key: api_key),
          code: require_string(h, "code", envelope: envelope, api_key: api_key),
          fld_id: first_present_string(h, %w[fld_id folder_id], envelope: envelope, api_key: api_key)
        )
      end

      files = raw_files.map { |item| parse_file_list_item(item, envelope: envelope, api_key: api_key) }
      FolderListResult.new(folders: folders, files: files)
    end

    def parse_file_list_page(envelope, api_key:)
      res = require_hash(envelope["result"], field: "result", envelope: envelope, api_key: api_key)
      raw_files = require_array_or_nil(res["files"], field: "result.files", envelope: envelope, api_key: api_key)
      files = raw_files.map { |item| parse_file_list_item(item, envelope: envelope, api_key: api_key) }

      FileListPage.new(
        total_pages: parse_int64(res["total_pages"], field: "total_pages", envelope: envelope, api_key: api_key),
        results: parse_int64(res["results"], field: "results", envelope: envelope, api_key: api_key),
        results_total: parse_int64(res["results_total"], field: "results_total", envelope: envelope, api_key: api_key),
        files: files
      )
    end

    def parse_file_check(envelope, api_key:)
      items = require_array_or_nil(envelope["result"], field: "result", envelope: envelope, api_key: api_key)
      items.map do |item|
        h = require_hash(item, field: "result[]", envelope: envelope, api_key: api_key)
        FileStatusItem.new(
          file_code: first_present_string(h, %w[filecode file_code], envelope: envelope, api_key: api_key),
          status: require_string(h, "status", envelope: envelope, api_key: api_key)
        )
      end.freeze
    end

    def parse_file_info(envelope, api_key:)
      items = require_array_or_nil(envelope["result"], field: "result", envelope: envelope, api_key: api_key)
      items.map do |item|
        h = require_hash(item, field: "result[]", envelope: envelope, api_key: api_key)
        FileInfoItem.new(
          file_code: first_present_string(h, %w[filecode file_code], envelope: envelope, api_key: api_key),
          title: require_string(h, "title", envelope: envelope, api_key: api_key),
          status: parse_int64(h["status"], field: "status", envelope: envelope, api_key: api_key),
          size: parse_int64(h["size"], field: "size", envelope: envelope, api_key: api_key),
          length: parse_int64(h["length"], field: "length", envelope: envelope, api_key: api_key),
          views: parse_int64(h["views"], field: "views", envelope: envelope, api_key: api_key),
          canplay: parse_bool(h["canplay"], field: "canplay", envelope: envelope, api_key: api_key),
          single_img: require_string(h, "single_img", envelope: envelope, api_key: api_key),
          splash_img: require_string(h, "splash_img", envelope: envelope, api_key: api_key),
          protected_embed: require_string(h, "protected_embed", envelope: envelope, api_key: api_key),
          protected_download: first_present_string(h, %w[protected_dl protected_download], envelope: envelope, api_key: api_key),
          uploaded: require_string(h, "uploaded", envelope: envelope, api_key: api_key),
          last_view: nullable_timestamp(h["last_view"])
        )
      end.freeze
    end

    def parse_file_images(envelope, api_key:)
      items = require_array_or_nil(envelope["result"], field: "result", envelope: envelope, api_key: api_key)
      items.map do |item|
        h = require_hash(item, field: "result[]", envelope: envelope, api_key: api_key)
        FileImageItem.new(
          file_code: first_present_string(h, %w[filecode file_code], envelope: envelope, api_key: api_key),
          title: require_string(h, "title", envelope: envelope, api_key: api_key),
          status: parse_int64(h["status"], field: "status", envelope: envelope, api_key: api_key),
          single_img: require_string(h, "single_img", envelope: envelope, api_key: api_key),
          thumb_img: require_string(h, "thumb_img", envelope: envelope, api_key: api_key),
          splash_img: require_string(h, "splash_img", envelope: envelope, api_key: api_key)
        )
      end.freeze
    end

    def parse_search_videos(envelope, api_key:)
      raw = envelope["result"]
      return [].freeze if raw.nil?
      return [].freeze if raw.is_a?(Hash) && raw.empty?

      if raw.is_a?(String)
        lower = raw.strip.downcase
        return [].freeze if ["", "true", "false"].include?(lower)

        raise shape_error("Unexpected string for search/videos result.", envelope: envelope, api_key: api_key)
      end

      unless raw.is_a?(Array)
        raise shape_error("Expected array, empty/boolean string, empty object, or null for search/videos result.", envelope: envelope, api_key: api_key)
      end

      raw.map { |item| parse_file_list_item(item, envelope: envelope, api_key: api_key) }.freeze
    end
  end
end
