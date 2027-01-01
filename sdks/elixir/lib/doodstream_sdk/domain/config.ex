defmodule DoodStreamSDK.Domain.RetryPolicy do
  @moduledoc """
  Immutable retry and backoff configuration used by `RetryTransport`.

  All durations are expressed in milliseconds.
  """

  alias DoodStreamSDK.Error

  @type t :: %__MODULE__{
          max_retries: non_neg_integer(),
          base_delay_ms: non_neg_integer(),
          max_delay_ms: non_neg_integer(),
          max_retry_after_ms: non_neg_integer(),
          jitter: float()
        }

  defstruct max_retries: 3,
            base_delay_ms: 500,
            max_delay_ms: 30_000,
            max_retry_after_ms: 60_000,
            jitter: 0.2

  @spec new(keyword() | t()) :: {:ok, t()} | {:error, Error.t()}
  def new(%__MODULE__{} = policy) do
    validate(policy)
  end

  def new(opts) when is_list(opts) do
    policy = %__MODULE__{
      max_retries: Keyword.get(opts, :max_retries, 3),
      base_delay_ms: Keyword.get(opts, :base_delay_ms, 500),
      max_delay_ms: Keyword.get(opts, :max_delay_ms, 30_000),
      max_retry_after_ms: Keyword.get(opts, :max_retry_after_ms, 60_000),
      jitter: Keyword.get(opts, :jitter, 0.2) * 1.0
    }

    validate(policy)
  rescue
    ArithmeticError ->
      {:error, Error.validation("jitter must be a finite number between 0.0 and 1.0.", field: "jitter")}
  end

  def new(_other) do
    {:error, Error.validation("retry_policy must be a RetryPolicy struct or keyword list.", field: "retry_policy")}
  end

  defp validate(%__MODULE__{} = policy) do
    cond do
      not (is_integer(policy.max_retries) and policy.max_retries >= 0) ->
        {:error, Error.validation("max_retries must be a non-negative integer.", field: "max_retries")}

      not (is_integer(policy.base_delay_ms) and policy.base_delay_ms >= 0) ->
        {:error, Error.validation("base_delay_ms must be a non-negative integer.", field: "base_delay_ms")}

      not (is_integer(policy.max_delay_ms) and policy.max_delay_ms >= 0) ->
        {:error, Error.validation("max_delay_ms must be a non-negative integer.", field: "max_delay_ms")}

      not (is_integer(policy.max_retry_after_ms) and policy.max_retry_after_ms >= 0) ->
        {:error,
         Error.validation("max_retry_after_ms must be a non-negative integer.", field: "max_retry_after_ms")}

      not (is_number(policy.jitter) and policy.jitter >= 0.0 and policy.jitter <= 1.0) ->
        {:error, Error.validation("jitter must be between 0.0 and 1.0.", field: "jitter")}

      true ->
        {:ok, %__MODULE__{policy | jitter: policy.jitter * 1.0}}
    end
  end
end

defmodule DoodStreamSDK.Domain.Config do
  @moduledoc """
  Immutable SDK configuration with redacted `Inspect` output.
  """

  alias DoodStreamSDK.Domain.RetryPolicy
  alias DoodStreamSDK.Error

  @default_base_url "https://doodapi.co/api"
  @default_embed_base_url "https://dood.so"
  @default_timeout_ms 30_000
  @default_upload_timeout_ms 600_000

  @type t :: %__MODULE__{
          api_key: String.t(),
          base_url: String.t(),
          embed_base_url: String.t(),
          timeout_ms: pos_integer(),
          upload_timeout_ms: pos_integer(),
          retry_policy: RetryPolicy.t(),
          rate_limiter: (-> term()) | nil,
          req_options: keyword(),
          transport: {module(), term()} | nil,
          sleep_fn: (non_neg_integer() -> term()) | nil,
          rng_fn: (-> float()) | nil
        }

  @enforce_keys [:api_key]
  defstruct [
    :api_key,
    base_url: @default_base_url,
    embed_base_url: @default_embed_base_url,
    timeout_ms: @default_timeout_ms,
    upload_timeout_ms: @default_upload_timeout_ms,
    retry_policy: %RetryPolicy{},
    rate_limiter: nil,
    req_options: [],
    transport: nil,
    sleep_fn: nil,
    rng_fn: nil
  ]

  @spec default_base_url() :: String.t()
  def default_base_url, do: @default_base_url

  @spec default_embed_base_url() :: String.t()
  def default_embed_base_url, do: @default_embed_base_url

  @spec default_timeout_ms() :: pos_integer()
  def default_timeout_ms, do: @default_timeout_ms

  @spec default_upload_timeout_ms() :: pos_integer()
  def default_upload_timeout_ms, do: @default_upload_timeout_ms

  @spec new(String.t(), keyword()) :: {:ok, t()} | {:error, Error.t()}
  def new(api_key, opts \\ []) do
    with {:ok, key} <- validate_api_key(api_key),
         {:ok, base_url} <- normalize_base_url(Keyword.get(opts, :base_url, @default_base_url), "base_url"),
         {:ok, embed_base_url} <-
           normalize_base_url(Keyword.get(opts, :embed_base_url, @default_embed_base_url), "embed_base_url"),
         {:ok, timeout_ms} <- validate_positive_int(Keyword.get(opts, :timeout_ms, @default_timeout_ms), "timeout_ms"),
         {:ok, upload_timeout_ms} <-
           validate_positive_int(Keyword.get(opts, :upload_timeout_ms, @default_upload_timeout_ms), "upload_timeout_ms"),
         {:ok, retry_policy} <- RetryPolicy.new(Keyword.get(opts, :retry_policy, %RetryPolicy{})),
         {:ok, rate_limiter} <- validate_optional_fun(Keyword.get(opts, :rate_limiter), 0, "rate_limiter"),
         {:ok, sleep_fn} <- validate_optional_fun(Keyword.get(opts, :sleep_fn), 1, "sleep_fn"),
         {:ok, rng_fn} <- validate_optional_fun(Keyword.get(opts, :rng_fn), 0, "rng_fn"),
         {:ok, req_options} <- validate_req_options(Keyword.get(opts, :req_options, [])),
         {:ok, transport} <- validate_transport(Keyword.get(opts, :transport)) do
      {:ok,
       %__MODULE__{
         api_key: key,
         base_url: base_url,
         embed_base_url: embed_base_url,
         timeout_ms: timeout_ms,
         upload_timeout_ms: upload_timeout_ms,
         retry_policy: retry_policy,
         rate_limiter: rate_limiter,
         req_options: req_options,
         transport: transport,
         sleep_fn: sleep_fn,
         rng_fn: rng_fn
       }}
    end
  end

  @spec new!(String.t(), keyword()) :: t()
  def new!(api_key, opts \\ []) do
    case new(api_key, opts) do
      {:ok, config} -> config
      {:error, err} -> raise err
    end
  end

  @doc """
  Validates an `http://` or `https://` base URL and strips trailing slashes.
  """
  @spec normalize_base_url(String.t(), String.t()) :: {:ok, String.t()} | {:error, Error.t()}
  def normalize_base_url(value, field) when is_binary(value) do
    trimmed = String.trim(value)

    cond do
      trimmed == "" ->
        {:error, Error.validation("#{field} must not be blank.", field: field)}

      Regex.match?(~r/\s/, trimmed) ->
        {:error, Error.validation("#{field} must not contain whitespace.", field: field)}

      true ->
        uri = URI.parse(trimmed)
        scheme = if is_binary(uri.scheme), do: String.downcase(uri.scheme), else: ""

        if scheme in ["http", "https"] and is_binary(uri.host) and uri.host != "" do
          {:ok, String.trim_trailing(trimmed, "/")}
        else
          {:error, Error.validation("#{field} must be an absolute http or https URL.", field: field)}
        end
    end
  end

  def normalize_base_url(_value, field) do
    {:error, Error.validation("#{field} must be a non-empty string.", field: field)}
  end

  defp validate_api_key(value) when is_binary(value) do
    trimmed = String.trim(value)

    if trimmed == "" do
      {:error, Error.validation("api_key must not be blank.", field: "api_key")}
    else
      {:ok, trimmed}
    end
  end

  defp validate_api_key(_value) do
    {:error, Error.validation("api_key must be a non-empty string.", field: "api_key")}
  end

  defp validate_positive_int(value, _field) when is_integer(value) and value >= 1, do: {:ok, value}

  defp validate_positive_int(_value, field) do
    {:error, Error.validation("#{field} must be a positive integer.", field: field)}
  end

  defp validate_optional_fun(nil, _arity, _field), do: {:ok, nil}

  defp validate_optional_fun(fun, arity, _field) when is_function(fun, arity), do: {:ok, fun}

  defp validate_optional_fun(_other, arity, field) do
    {:error, Error.validation("#{field} must be a #{arity}-arity function or nil.", field: field)}
  end

  defp validate_req_options(opts) when is_list(opts) do
    if Keyword.keyword?(opts) do
      {:ok, opts}
    else
      {:error, Error.validation("req_options must be a keyword list.", field: "req_options")}
    end
  end

  defp validate_req_options(_other) do
    {:error, Error.validation("req_options must be a keyword list.", field: "req_options")}
  end

  defp validate_transport(nil), do: {:ok, nil}

  defp validate_transport({mod, _state} = transport) when is_atom(mod), do: {:ok, transport}

  defp validate_transport(_other) do
    {:error, Error.validation("transport must be a {module, state} tuple or nil.", field: "transport")}
  end
end

defimpl Inspect, for: DoodStreamSDK.Domain.Config do
  def inspect(config, _opts) do
    req_keys = Keyword.keys(config.req_options || [])

    transport_desc =
      case config.transport do
        {mod, _state} -> Atom.to_string(mod)
        nil -> "nil"
      end

    "#DoodStreamSDK.Domain.Config<" <>
      "api_key: \"[REDACTED]\", " <>
      "base_url: #{Kernel.inspect(config.base_url)}, " <>
      "embed_base_url: #{Kernel.inspect(config.embed_base_url)}, " <>
      "timeout_ms: #{Kernel.inspect(config.timeout_ms)}, " <>
      "upload_timeout_ms: #{Kernel.inspect(config.upload_timeout_ms)}, " <>
      "retry_policy: #{Kernel.inspect(config.retry_policy)}, " <>
      "rate_limiter?: #{not is_nil(config.rate_limiter)}, " <>
      "req_option_keys: #{Kernel.inspect(req_keys)}, " <>
      "transport: #{transport_desc}>"
  end
end
