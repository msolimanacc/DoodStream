# frozen_string_literal: true

require "date"
require "time"

module DoodStreamSDK
  # Transport decorator enforcing optional per-attempt rate limiting and idempotency-safe retries.
  class RetryTransport < HttpTransportPort
    MONTH_PREFIXES = {
      "jan" => 1, "feb" => 2, "mar" => 3, "apr" => 4,
      "may" => 5, "jun" => 6, "jul" => 7, "aug" => 8,
      "sep" => 9, "oct" => 10, "nov" => 11, "dec" => 12
    }.freeze

    attr_reader :inner

    def initialize(inner, policy:, rate_limiter: nil, api_key:, sleep_fn: nil, rng_fn: nil)
      @inner = inner
      @policy = policy
      @rate_limiter = rate_limiter
      @api_key = api_key
      @sleep_fn = sleep_fn || ->(secs) { sleep(secs) }
      @rng_fn = rng_fn || -> { rand }
    end

    def get(path, query, idempotent:)
      attempt = 0
      loop do
        acquire_rate_limit
        begin
          resp = @inner.get(path, query, idempotent: idempotent)
          rate_limited = rate_limited?(resp)
          retryable_5xx = idempotent && transient_5xx?(resp)

          if (rate_limited || retryable_5xx) && attempt < @policy.max_retries
            delay = compute_backoff(attempt, resp.retry_after)
            @sleep_fn.call(delay) if delay.positive?
            attempt += 1
            next
          end

          return resp
        rescue NetworkError => e
          if idempotent && attempt < @policy.max_retries
            delay = compute_backoff(attempt, nil)
            @sleep_fn.call(delay) if delay.positive?
            attempt += 1
            next
          end

          safe_msg = Redact.redact_api_key(e.message, @api_key)
          raise NetworkError.new(safe_msg, is_timeout: e.timeout?), cause: nil
        end
      end
    end

    def post_multipart(absolute_url, fields, upload)
      unless upload.replayable
        acquire_rate_limit
        begin
          return @inner.post_multipart(absolute_url, fields, upload)
        rescue NetworkError => e
          safe_msg = Redact.redact_api_key(e.message, @api_key)
          raise NetworkError.new(safe_msg, is_timeout: e.timeout?), cause: nil
        end
      end

      attempt = 0
      loop do
        acquire_rate_limit
        begin
          resp = @inner.post_multipart(absolute_url, fields, upload)
          # Retry ONLY 429 (HTTP or envelope) on replayable uploads; NEVER 5xx.
          if rate_limited?(resp) && attempt < @policy.max_retries
            delay = compute_backoff(attempt, resp.retry_after)
            @sleep_fn.call(delay) if delay.positive?
            attempt += 1
            next
          end

          return resp
        rescue NetworkError => e
          safe_msg = Redact.redact_api_key(e.message, @api_key)
          raise NetworkError.new(safe_msg, is_timeout: e.timeout?), cause: nil
        end
      end
    end

    def inspect
      "#<DoodStreamSDK::RetryTransport inner=#{@inner.inspect} policy=#{@policy.inspect} " \
        "rate_limiter=#{!@rate_limiter.nil?} api_key=\"[REDACTED]\">"
    end

    alias_method :to_s, :inspect

    # Parses a Retry-After header as delta-seconds or HTTP-date, guarding against
    # NaN, Inf, -Inf, negative values, non-ASCII HTTP-date slicing, and overflow.
    def self.parse_retry_after(raw, max_retry_after)
      return nil if raw.nil?

      max_secs = max_retry_after.to_f
      return 0.0 if !max_secs.finite? || max_secs <= 0.0

      trimmed = raw.to_s.strip
      return nil if trimmed.empty?

      lower = trimmed.downcase
      return nil if lower.include?("nan") || lower.include?("inf")

      # Try numeric delta-seconds first.
      if trimmed.match?(/\A[+-]?(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?\z/)
        secs = Float(trimmed, exception: false)
        return max_secs if secs.nil? || secs.infinite? == 1
        return nil if secs.nan? || secs.infinite? == -1 || secs < 0.0
        return max_secs if secs >= max_secs

        return secs
      end

      # Try RFC 7231 HTTP-date (ASCII only to avoid non-ASCII slicing issues).
      target_unix = parse_http_date_unix(trimmed)
      return nil if target_unix.nil?

      delta = target_unix - Time.now.to_i
      return 0.0 if delta <= 0
      return max_secs if delta >= max_secs

      delta.to_f
    end

    def self.parse_http_date_unix(input)
      return nil unless input.ascii_only?

      rest = input.include?(",") ? input.split(",", 2)[1].strip : input.strip
      parts = rest.split

      if parts.length == 5 && parts[4].casecmp?("GMT")
        day = parse_uint(parts[0])
        month = parse_month(parts[1])
        year = parse_uint(parts[2])
        hms = parts[3]
      elsif parts.length == 3 && parts[2].casecmp?("GMT")
        dmy = parts[0].split("-")
        return nil unless dmy.length == 3

        day = parse_uint(dmy[0])
        month = parse_month(dmy[1])
        year = parse_uint(dmy[2])
        year += (year >= 70 ? 1900 : 2000) if year && year < 100
        hms = parts[1]
      elsif parts.length == 5
        month = parse_month(parts[1])
        day = parse_uint(parts[2])
        year = parse_uint(parts[4])
        hms = parts[3]
      else
        return nil
      end

      return nil unless day && month && year

      hms_parts = hms.split(":")
      return nil unless hms_parts.length == 3

      hour = parse_uint(hms_parts[0])
      min = parse_uint(hms_parts[1])
      sec = parse_uint(hms_parts[2])
      return nil unless hour && min && sec
      return nil unless Date.valid_date?(year, month, day) && hour <= 23 && min <= 59 && sec <= 59

      Time.utc(year, month, day, hour, min, sec).to_i
    rescue ArgumentError, RangeError
      nil
    end

    def self.parse_month(token)
      return nil unless token.is_a?(String) && token.ascii_only? && token.length >= 3

      MONTH_PREFIXES[token[0, 3].downcase]
    end

    def self.parse_uint(token)
      return nil unless token.is_a?(String) && token.match?(/\A\d+\z/)

      Integer(token, 10)
    end

    private

    def acquire_rate_limit
      @rate_limiter&.acquire
    end

    def rate_limited?(resp)
      resp.status == 429 || Parsers.extract_envelope_status(resp.body) == 429
    end

    def transient_5xx?(resp)
      (500..599).cover?(resp.status) && !rate_limited?(resp)
    end

    def compute_backoff(attempt, retry_after_header)
      ra = self.class.parse_retry_after(retry_after_header, @policy.max_retry_after)
      return ra unless ra.nil?

      base = @policy.base_delay
      max = @policy.max_delay
      return 0.0 if !base.finite? || base <= 0.0 || !max.finite? || max <= 0.0

      secs = attempt >= 31 ? max : (base * (2.0**attempt))
      secs = max if !secs.finite? || secs > max

      jitter = @policy.jitter
      if jitter.positive?
        r = @rng_fn.call.to_f.clamp(0.0, 1.0)
        factor = (1.0 - jitter) + (2.0 * jitter * r)
        secs = (secs * factor).clamp(0.0, max)
      end

      secs >= max ? max : secs
    end
  end
end
