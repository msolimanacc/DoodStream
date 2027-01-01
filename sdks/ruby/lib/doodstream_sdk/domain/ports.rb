# frozen_string_literal: true

module DoodStreamSDK
  HttpResponse = Data.define(:status, :body, :headers, :retry_after) do
    def initialize(status:, body:, headers: {}, retry_after: nil)
      normalized_headers = {}
      headers.each { |k, v| normalized_headers[k.to_s.downcase] = v.to_s }
      resolved_retry_after = retry_after || normalized_headers["retry-after"]
      super(
        status: Integer(status),
        body: body.to_s,
        headers: normalized_headers.freeze,
        retry_after: resolved_retry_after
      )
    end
  end

  # Represents a multipart file upload payload.
  # When `replayable` is true, `source` must be a zero-arg callable returning a fresh open IO
  # per attempt (the SDK closes each yielded IO in `ensure`).
  # When `replayable` is false, `source` is a single-use open IO that is never buffered or retried.
  MultipartUpload = Data.define(:source, :filename, :content_type, :replayable) do
    def initialize(source:, filename:, content_type: "application/octet-stream", replayable: false)
      super(
        source: source,
        filename: filename,
        content_type: content_type,
        replayable: !!replayable
      )
    end
  end

  # Transport port implemented by HttpTransport, RetryTransport, or custom test doubles.
  class HttpTransportPort
    def get(_path, _query, idempotent:)
      raise NotImplementedError, "#{self.class}#get must be implemented"
    end

    def post_multipart(_absolute_url, _fields, _upload)
      raise NotImplementedError, "#{self.class}#post_multipart must be implemented"
    end
  end

  # Optional client-side rate limiter hook (10 req/s default when opted in).
  class RateLimiterPort
    def acquire
      raise NotImplementedError, "#{self.class}#acquire must be implemented"
    end
  end

  # Simple thread-safe token-bucket / spacing rate limiter (disabled unless passed to Client).
  class TokenBucketRateLimiter < RateLimiterPort
    def initialize(requests_per_second: 10.0, clock_fn: nil, sleep_fn: nil)
      unless requests_per_second.is_a?(Numeric) && requests_per_second.to_f.finite? && requests_per_second.to_f.positive?
        raise ValidationError.new("requests_per_second must be finite and > 0.", field: "requests_per_second")
      end

      @min_interval = 1.0 / requests_per_second.to_f
      @clock_fn = clock_fn || -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }
      @sleep_fn = sleep_fn || ->(secs) { sleep(secs) }
      @mutex = Mutex.new
      @next_allowed = nil
    end

    def acquire
      wait_time = 0.0
      @mutex.synchronize do
        now = @clock_fn.call
        if @next_allowed.nil? || now >= @next_allowed
          @next_allowed = now + @min_interval
        else
          wait_time = @next_allowed - now
          @next_allowed += @min_interval
        end
      end
      @sleep_fn.call(wait_time) if wait_time.positive?
    end
  end
end
