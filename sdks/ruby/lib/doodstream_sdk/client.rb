# frozen_string_literal: true

module DoodStreamSDK
  # High-level client exposing DoodStream's 21 HTTP operations and zero-network embed extras.
  class Client
    attr_reader :config, :account, :upload, :remote_upload, :folders, :files, :extras

    def initialize(
      api_key: nil,
      config: nil,
      base_url: DEFAULT_BASE_URL,
      embed_base_url: DEFAULT_EMBED_BASE_URL,
      timeout: DEFAULT_TIMEOUT,
      upload_timeout: DEFAULT_UPLOAD_TIMEOUT,
      max_retries: DEFAULT_MAX_RETRIES,
      base_delay: DEFAULT_BASE_DELAY,
      max_delay: DEFAULT_MAX_DELAY,
      max_retry_after: DEFAULT_MAX_RETRY_AFTER,
      jitter: DEFAULT_JITTER,
      rate_limiter: nil,
      transport: nil,
      sleep_fn: nil,
      rng_fn: nil
    )
      @config = if config
                  raise ValidationError.new("config must be a DoodStreamSDK::Config.", field: "config") unless config.is_a?(Config)

                  config
                else
                  policy = RetryPolicy.new(
                    max_retries: max_retries,
                    base_delay: base_delay,
                    max_delay: max_delay,
                    max_retry_after: max_retry_after,
                    jitter: jitter
                  )
                  Config.new(
                    api_key: api_key,
                    base_url: base_url,
                    embed_base_url: embed_base_url,
                    timeout: timeout,
                    upload_timeout: upload_timeout,
                    retry_policy: policy,
                    rate_limiter: rate_limiter
                  )
                end

      base_transport = transport || HttpTransport.new(@config)
      @transport = RetryTransport.new(
        base_transport,
        policy: @config.retry_policy,
        rate_limiter: @config.rate_limiter,
        api_key: @config.api_key,
        sleep_fn: sleep_fn,
        rng_fn: rng_fn
      )

      @account = AccountService.new(@transport, @config)
      @upload = UploadService.new(@transport, @config)
      @remote_upload = RemoteUploadService.new(@transport, @config)
      @folders = FolderService.new(@transport, @config)
      @files = FileService.new(@transport, @config)
      @extras = ExtrasService.new(@config.embed_base_url)
    end

    def inspect
      "#<DoodStreamSDK::Client base_url=#{@config.base_url.inspect} " \
        "embed_base_url=#{@config.embed_base_url.inspect} api_key=\"[REDACTED]\">"
    end

    alias_method :to_s, :inspect
  end
end
