defmodule DoodStreamSDK.Error do
  @moduledoc """
  Unified exception struct returned in `{:error, %DoodStreamSDK.Error{}}` tuples
  (and raised by `DoodStreamSDK.new/2` on invalid configuration).

  Raw API keys and unredacted transport exception structs are never stored on
  this struct.
  """

  @type error_type ::
          :validation
          | :authentication
          | :rate_limit
          | :not_found
          | :api
          | :network

  @type t :: %__MODULE__{
          type: error_type(),
          message: String.t(),
          status: integer() | nil,
          http_status: integer() | nil,
          server_time: String.t() | nil,
          snippet: String.t() | nil,
          api_message: String.t() | nil,
          retry_after: non_neg_integer() | nil,
          field: String.t() | nil,
          is_timeout: boolean()
        }

  defexception [
    :type,
    :message,
    :status,
    :http_status,
    :server_time,
    :snippet,
    :api_message,
    :retry_after,
    :field,
    is_timeout: false
  ]

  @spec validation(String.t(), keyword()) :: t()
  def validation(message, opts \\ []) when is_binary(message) do
    build(:validation, message, opts)
  end

  @spec authentication(String.t(), keyword()) :: t()
  def authentication(message, opts \\ []) when is_binary(message) do
    build(:authentication, message, opts)
  end

  @spec rate_limit(String.t(), keyword()) :: t()
  def rate_limit(message, opts \\ []) when is_binary(message) do
    build(:rate_limit, message, opts)
  end

  @spec not_found(String.t(), keyword()) :: t()
  def not_found(message, opts \\ []) when is_binary(message) do
    build(:not_found, message, opts)
  end

  @spec api(String.t(), keyword()) :: t()
  def api(message, opts \\ []) when is_binary(message) do
    build(:api, message, opts)
  end

  @spec network(String.t(), keyword()) :: t()
  def network(message, opts \\ []) when is_binary(message) do
    build(:network, message, opts)
  end

  @impl true
  def message(%__MODULE__{message: msg}) when is_binary(msg), do: msg

  defp build(type, message, opts) do
    %__MODULE__{
      type: type,
      message: message,
      status: Keyword.get(opts, :status),
      http_status: Keyword.get(opts, :http_status),
      server_time: Keyword.get(opts, :server_time),
      snippet: Keyword.get(opts, :snippet),
      api_message: Keyword.get(opts, :api_message),
      retry_after: Keyword.get(opts, :retry_after),
      field: Keyword.get(opts, :field),
      is_timeout: Keyword.get(opts, :is_timeout, false)
    }
  end
end
