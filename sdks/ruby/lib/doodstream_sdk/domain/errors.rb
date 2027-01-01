# frozen_string_literal: true

module DoodStreamSDK
  # Base error class for all DoodStream SDK exceptions.
  class DoodStreamError < StandardError
  end

  # Raised when caller input fails client-side validation before making an HTTP request.
  class ValidationError < DoodStreamError
    attr_reader :field

    def initialize(message, field: nil)
      @field = field
      super(message)
    end
  end

  # Raised when DoodStream rejects API credentials (401/403 or canonical auth-failure messages).
  class AuthenticationError < DoodStreamError
    attr_reader :status, :http_status, :server_time, :snippet, :api_message

    def initialize(message, status: nil, http_status: nil, server_time: nil, snippet: nil, api_message: nil)
      @status = status
      @http_status = http_status
      @server_time = server_time
      @snippet = snippet
      @api_message = api_message
      super(message)
    end
  end

  # Raised when DoodStream rate-limits a request (HTTP 429 or envelope status "429"/429).
  class RateLimitError < DoodStreamError
    attr_reader :status, :http_status, :server_time, :snippet, :api_message, :retry_after

    def initialize(message, status: 429, http_status: nil, server_time: nil, snippet: nil, api_message: nil, retry_after: nil)
      @status = status
      @http_status = http_status
      @server_time = server_time
      @snippet = snippet
      @api_message = api_message
      @retry_after = retry_after
      super(message)
    end
  end

  # Raised when a requested DoodStream resource is not found (HTTP or envelope status 404).
  class NotFoundError < DoodStreamError
    attr_reader :status, :http_status, :server_time, :snippet, :api_message

    def initialize(message, status: 404, http_status: nil, server_time: nil, snippet: nil, api_message: nil)
      @status = status
      @http_status = http_status
      @server_time = server_time
      @snippet = snippet
      @api_message = api_message
      super(message)
    end
  end

  # Raised for non-200 API envelopes, unexpected payload shapes, or non-JSON HTTP errors (e.g. CDN 502 HTML).
  class ApiError < DoodStreamError
    attr_reader :status, :http_status, :server_time, :snippet, :api_message

    def initialize(message, status: nil, http_status: nil, server_time: nil, snippet: nil, api_message: nil)
      @status = status
      @http_status = http_status
      @server_time = server_time
      @snippet = snippet
      @api_message = api_message
      super(message)
    end
  end

  # Raised on transport-level failures (timeouts, connection resets, DNS errors).
  # Underlying Faraday errors are never chained as `cause` so `?key=` cannot leak.
  class NetworkError < DoodStreamError
    attr_reader :is_timeout

    def initialize(message, is_timeout: false)
      @is_timeout = is_timeout
      super(message)
    end

    def timeout?
      @is_timeout
    end
  end
end
