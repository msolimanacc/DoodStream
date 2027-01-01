defmodule DoodStreamSDK.Client do
  @moduledoc """
  Immutable DoodStream API client handle holding validated configuration and the
  retry-wrapped `HttpTransport`.

  `Inspect` output always redacts the configured API key.
  """

  alias DoodStreamSDK.Domain.Config
  alias DoodStreamSDK.Domain.MultipartUpload
  alias DoodStreamSDK.Error
  alias DoodStreamSDK.Infrastructure.Parsers

  @type t :: %__MODULE__{
          config: Config.t(),
          transport: {module(), term()}
        }

  @enforce_keys [:config, :transport]
  defstruct [:config, :transport]

  @doc false
  @spec get_envelope(t(), String.t(), map(), keyword()) :: {:ok, map()} | {:error, Error.t()}
  def get_envelope(%__MODULE__{config: config, transport: {mod, state}}, path, query, opts) do
    with {:ok, resp} <- mod.get(state, path, query, opts) do
      Parsers.parse_envelope(resp,
        api_key: config.api_key,
        max_retry_after_ms: config.retry_policy.max_retry_after_ms
      )
    end
  end

  @doc false
  @spec post_multipart_envelope(t(), String.t(), [{String.t(), String.t()}], MultipartUpload.t()) ::
          {:ok, map()} | {:error, Error.t()}
  def post_multipart_envelope(%__MODULE__{config: config, transport: {mod, state}}, absolute_url, fields, upload) do
    with {:ok, resp} <- mod.post_multipart(state, absolute_url, fields, upload, []) do
      Parsers.parse_envelope(resp,
        api_key: config.api_key,
        max_retry_after_ms: config.retry_policy.max_retry_after_ms
      )
    end
  end
end

defimpl Inspect, for: DoodStreamSDK.Client do
  def inspect(client, _opts) do
    {mod, _state} = client.transport

    "#DoodStreamSDK.Client<" <>
      "base_url: #{Kernel.inspect(client.config.base_url)}, " <>
      "embed_base_url: #{Kernel.inspect(client.config.embed_base_url)}, " <>
      "api_key: \"[REDACTED]\", " <>
      "transport: #{Atom.to_string(mod)}>"
  end
end

defmodule DoodStreamSDK do
  @moduledoc """
  Elixir 1.18–1.20 / OTP 27–29 SDK for the DoodStream HTTP API.

  Uses `Req` (`~> 0.7`) for HTTP transport and Elixir's built-in `JSON` module.

  ## Quick start

      client = DoodStreamSDK.new(System.fetch_env!("DOODSTREAM_API_KEY"))
      {:ok, info} = DoodStreamSDK.Account.info(client)
      {:ok, page} = DoodStreamSDK.Files.list(client, per_page: 25)
  """

  alias DoodStreamSDK.Client
  alias DoodStreamSDK.Domain.Config
  alias DoodStreamSDK.Infrastructure.ReqTransport
  alias DoodStreamSDK.Infrastructure.RetryTransport

  @spec default_base_url() :: String.t()
  def default_base_url, do: Config.default_base_url()

  @spec default_embed_base_url() :: String.t()
  def default_embed_base_url, do: Config.default_embed_base_url()

  @doc """
  Constructs an immutable `%DoodStreamSDK.Client{}` struct.

  Raises `%DoodStreamSDK.Error{type: :validation}` if `api_key` or any option is
  invalid.

  Options:
  - `:base_url` - API base URL (default `"https://doodapi.co/api"`)
  - `:embed_base_url` - Embed base URL (default `"https://dood.so"`)
  - `:timeout_ms` - standard request timeout in ms (default `30_000`)
  - `:upload_timeout_ms` - upload request timeout in ms (default `600_000`)
  - `:retry_policy` - `%DoodStreamSDK.Domain.RetryPolicy{}` or keyword list
  - `:rate_limiter` - optional 0-arity function invoked once before each attempt
  - `:req_options` - extra keyword options passed to `Req.request/1` (e.g. `[plug: {Req.Test, stub}]`)
  - `:transport` - custom `{module, state}` implementing `DoodStreamSDK.Domain.HttpTransport`
  - `:sleep_fn` - optional 1-arity sleep function (in ms) for testing retries
  - `:rng_fn` - optional 0-arity jitter RNG returning `0.0..1.0` for testing retries
  """
  @spec new(String.t(), keyword()) :: Client.t()
  def new(api_key, opts \\ []) do
    config = Config.new!(api_key, opts)
    inner = config.transport || {ReqTransport, ReqTransport.new(config)}

    retry =
      RetryTransport.new(
        inner,
        config.retry_policy,
        config.api_key,
        rate_limiter: config.rate_limiter,
        sleep_fn: config.sleep_fn,
        rng_fn: config.rng_fn
      )

    %Client{
      config: config,
      transport: {RetryTransport, retry}
    }
  end
end
