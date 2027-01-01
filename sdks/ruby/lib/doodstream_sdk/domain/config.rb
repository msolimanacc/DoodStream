# frozen_string_literal: true

require "uri"

module DoodStreamSDK
  DEFAULT_BASE_URL = "https://doodapi.co/api"
  DEFAULT_EMBED_BASE_URL = "https://dood.so"
  DEFAULT_TIMEOUT = 30.0
  DEFAULT_UPLOAD_TIMEOUT = 600.0
  DEFAULT_MAX_RETRIES = 3
  DEFAULT_BASE_DELAY = 0.5
  DEFAULT_MAX_DELAY = 30.0
  DEFAULT_MAX_RETRY_AFTER = 60.0
  DEFAULT_JITTER = 0.25

  RetryPolicy = Data.define(
    :max_retries,
    :base_delay,
    :max_delay,
    :max_retry_after,
    :jitter
  ) do
    def initialize(
      max_retries: DEFAULT_MAX_RETRIES,
      base_delay: DEFAULT_BASE_DELAY,
      max_delay: DEFAULT_MAX_DELAY,
      max_retry_after: DEFAULT_MAX_RETRY_AFTER,
      jitter: DEFAULT_JITTER
    )
      raise ValidationError.new("max_retries must be a non-negative integer.", field: "max_retries") unless max_retries.is_a?(Integer) && max_retries >= 0
      raise ValidationError.new("base_delay must be finite and >= 0.", field: "base_delay") unless ConfigHelpers.finite_non_negative?(base_delay)
      raise ValidationError.new("max_delay must be finite and >= 0.", field: "max_delay") unless ConfigHelpers.finite_non_negative?(max_delay)
      raise ValidationError.new("max_retry_after must be finite and >= 0.", field: "max_retry_after") unless ConfigHelpers.finite_non_negative?(max_retry_after)
      raise ValidationError.new("jitter must be finite and between 0.0 and 1.0.", field: "jitter") unless ConfigHelpers.finite_number?(jitter) && jitter >= 0.0 && jitter <= 1.0

      super(
        max_retries: max_retries,
        base_delay: base_delay.to_f,
        max_delay: max_delay.to_f,
        max_retry_after: max_retry_after.to_f,
        jitter: jitter.to_f
      )
    end
  end

  module ConfigHelpers
    module_function

    def finite_number?(val)
      val.is_a?(Numeric) && val.to_f.finite?
    end

    def finite_non_negative?(val)
      finite_number?(val) && val.to_f >= 0.0
    end

    def normalize_base_url(raw, field)
      raise ValidationError.new("#{field} must be a non-empty string.", field: field) unless raw.is_a?(String)

      trimmed = raw.strip
      raise ValidationError.new("#{field} must not be blank.", field: field) if trimmed.empty?
      raise ValidationError.new("#{field} must not contain whitespace.", field: field) if trimmed.match?(/\s/)

      uri = URI.parse(trimmed)
      unless %w[http https].include?(uri.scheme&.downcase) && uri.host && !uri.host.empty?
        raise ValidationError.new("#{field} must be an absolute http or https URL.", field: field)
      end

      if uri.query || uri.fragment
        raise ValidationError.new("#{field} must not include a query string or fragment.", field: field)
      end

      trimmed.sub(%r{/+\z}, "")
    rescue URI::InvalidURIError
      raise ValidationError.new("#{field} must be a valid absolute http or https URL.", field: field)
    end
  end

  Config = Data.define(
    :api_key,
    :base_url,
    :embed_base_url,
    :timeout,
    :upload_timeout,
    :retry_policy,
    :rate_limiter
  ) do
    def initialize(
      api_key:,
      base_url: DEFAULT_BASE_URL,
      embed_base_url: DEFAULT_EMBED_BASE_URL,
      timeout: DEFAULT_TIMEOUT,
      upload_timeout: DEFAULT_UPLOAD_TIMEOUT,
      retry_policy: RetryPolicy.new,
      rate_limiter: nil
    )
      raise ValidationError.new("api_key must be a non-empty string.", field: "api_key") unless api_key.is_a?(String) && !api_key.strip.empty?
      raise ValidationError.new("timeout must be finite and > 0.", field: "timeout") unless ConfigHelpers.finite_number?(timeout) && timeout.to_f.positive?
      raise ValidationError.new("upload_timeout must be finite and > 0.", field: "upload_timeout") unless ConfigHelpers.finite_number?(upload_timeout) && upload_timeout.to_f.positive?

      super(
        api_key: api_key,
        base_url: ConfigHelpers.normalize_base_url(base_url, "base_url"),
        embed_base_url: ConfigHelpers.normalize_base_url(embed_base_url, "embed_base_url"),
        timeout: timeout.to_f,
        upload_timeout: upload_timeout.to_f,
        retry_policy: retry_policy,
        rate_limiter: rate_limiter
      )
    end

    def inspect
      "#<DoodStreamSDK::Config api_key=\"[REDACTED]\" base_url=#{base_url.inspect} " \
        "embed_base_url=#{embed_base_url.inspect} timeout=#{timeout.inspect} " \
        "upload_timeout=#{upload_timeout.inspect} retry_policy=#{retry_policy.inspect} " \
        "rate_limiter=#{!rate_limiter.nil?}>"
    end

    alias_method :to_s, :inspect
  end
end
