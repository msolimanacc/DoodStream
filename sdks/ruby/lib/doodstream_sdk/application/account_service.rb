# frozen_string_literal: true

module DoodStreamSDK
  # Account profile, daily stats, and DMCA takedown listing operations (3 GET endpoints).
  class AccountService
    def initialize(transport, config)
      @transport = transport
      @config = config
    end

    def info
      resp = @transport.get("/account/info", {}, idempotent: true)
      env = Parsers.parse_envelope(resp, api_key: @config.api_key, max_retry_after: @config.retry_policy.max_retry_after)
      Parsers.parse_account_info(env, api_key: @config.api_key)
    end

    def stats(last: nil, from_date: nil, to_date: nil)
      query = {}
      query["last"] = Validation.require_positive_int(last, "last").to_s unless last.nil?
      query["from_date"] = Validation.validate_date(from_date, "from_date") unless from_date.nil?
      query["to_date"] = Validation.validate_date(to_date, "to_date") unless to_date.nil?

      resp = @transport.get("/account/stats", query, idempotent: true)
      env = Parsers.parse_envelope(resp, api_key: @config.api_key, max_retry_after: @config.retry_policy.max_retry_after)
      Parsers.parse_account_stats(env, api_key: @config.api_key)
    end

    def dmca_list(per_page: nil, page: nil)
      query = {}
      query["per_page"] = Validation.require_positive_int(per_page, "per_page").to_s unless per_page.nil?
      query["page"] = Validation.require_positive_int(page, "page").to_s unless page.nil?

      resp = @transport.get("/dmca/list", query, idempotent: true)
      env = Parsers.parse_envelope(resp, api_key: @config.api_key, max_retry_after: @config.retry_policy.max_retry_after)
      Parsers.parse_dmca_list(env, api_key: @config.api_key)
    end

    def inspect
      "#<DoodStreamSDK::AccountService base_url=#{@config.base_url.inspect} api_key=\"[REDACTED]\">"
    end

    alias_method :to_s, :inspect
  end
end
