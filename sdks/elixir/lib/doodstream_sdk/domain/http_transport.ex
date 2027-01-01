defmodule DoodStreamSDK.Domain.HttpTransport do
  @moduledoc """
  Behaviour implemented by HTTP transports (`ReqTransport`, `RetryTransport`,
  and custom test/mock transports).
  """

  alias DoodStreamSDK.Domain.MultipartUpload
  alias DoodStreamSDK.Domain.RawResponse
  alias DoodStreamSDK.Error

  @callback get(
              state :: term(),
              path :: String.t(),
              query :: map(),
              opts :: keyword()
            ) :: {:ok, RawResponse.t()} | {:error, Error.t()}

  @callback post_multipart(
              state :: term(),
              absolute_url :: String.t(),
              fields :: [{String.t(), String.t()}],
              upload :: MultipartUpload.t(),
              opts :: keyword()
            ) :: {:ok, RawResponse.t()} | {:error, Error.t()}
end
