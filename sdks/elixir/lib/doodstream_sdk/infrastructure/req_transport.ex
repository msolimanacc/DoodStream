defmodule DoodStreamSDK.Infrastructure.ReqTransport do
  @moduledoc """
  Default `HttpTransport` backed by `Req` (`~> 0.7`).

  Disables `Req`'s built-in retry, redirect following, and body decoding so that
  `RetryTransport` and `Parsers` retain exclusive control over retries,
  non-2xx status handling (including `3xx`), non-replayable upload streams, and
  strict JSON envelope validation.
  """

  @behaviour DoodStreamSDK.Domain.HttpTransport

  alias DoodStreamSDK.Domain.Config
  alias DoodStreamSDK.Domain.MultipartUpload
  alias DoodStreamSDK.Domain.RawResponse
  alias DoodStreamSDK.Error
  alias DoodStreamSDK.Infrastructure.Redact

  @timeout_reasons [:timeout, :recv_timeout, :connect_timeout, :checkout_timeout]

  @type t :: %__MODULE__{config: Config.t()}

  @enforce_keys [:config]
  defstruct [:config]

  @spec new(Config.t()) :: t()
  def new(%Config{} = config), do: %__MODULE__{config: config}

  @impl true
  def get(%__MODULE__{config: config}, path, query, _opts) do
    url = config.base_url <> path
    params = Map.put(query, "key", config.api_key)

    req_opts =
      Keyword.merge(config.req_options,
        method: :get,
        url: url,
        params: params,
        receive_timeout: config.timeout_ms,
        retry: false,
        redirect: false,
        decode_body: false
      )

    execute(req_opts, config.api_key)
  end

  @impl true
  def post_multipart(%__MODULE__{config: config}, absolute_url, fields, %MultipartUpload{} = upload, _opts) do
    boundary = "doodstream-" <> Base.encode16(:crypto.strong_rand_bytes(16), case: :lower)
    body_stream = build_multipart_stream(boundary, fields, upload)

    req_opts =
      Keyword.merge(config.req_options,
        method: :post,
        url: absolute_url,
        headers: [{"content-type", "multipart/form-data; boundary=#{boundary}"}],
        body: body_stream,
        receive_timeout: config.upload_timeout_ms,
        retry: false,
        redirect: false,
        decode_body: false
      )

    execute(req_opts, config.api_key)
  rescue
    err ->
      safe_msg = Redact.redact_api_key(Exception.message(err), config.api_key)
      {:error, Error.network("DoodStream upload stream error: #{safe_msg}", is_timeout: false)}
  end

  @doc """
  Builds a lazy `Stream` emitting a `multipart/form-data` body without buffering
  the uploaded file enumerable in memory.
  """
  @spec build_multipart_stream(String.t(), [{String.t(), String.t()}], MultipartUpload.t()) ::
          Enumerable.t()
  def build_multipart_stream(boundary, fields, %MultipartUpload{} = upload) do
    field_parts =
      Enum.map(fields, fn {name, value} ->
        safe_name = Redact.escape_multipart_filename(name)
        safe_value = Redact.sanitize_form_value(value)

        "--#{boundary}\r\n" <>
          "Content-Disposition: form-data; name=\"#{safe_name}\"\r\n\r\n" <>
          safe_value <>
          "\r\n"
      end)

    safe_filename = Redact.escape_multipart_filename(upload.filename)
    safe_content_type = Redact.sanitize_content_type(upload.content_type)

    file_header =
      "--#{boundary}\r\n" <>
        "Content-Disposition: form-data; name=\"file\"; filename=\"#{safe_filename}\"\r\n" <>
        "Content-Type: #{safe_content_type}\r\n\r\n"

    file_enum =
      if upload.replayable do
        upload.source.()
      else
        upload.source
      end

    closing = "\r\n--#{boundary}--\r\n"

    Stream.concat([
      field_parts,
      [file_header],
      file_enum,
      [closing]
    ])
  end

  defp execute(req_opts, api_key) do
    case Req.request(req_opts) do
      {:ok, %Req.Response{} = resp} ->
        {:ok,
         %RawResponse{
           status: resp.status,
           body: normalize_body(resp.body),
           retry_after: extract_retry_after(resp)
         }}

      {:error, %Req.TransportError{reason: reason} = err} ->
        is_timeout = reason in @timeout_reasons
        safe_msg = Redact.redact_api_key(Exception.message(err), api_key)
        {:error, Error.network("DoodStream transport error: #{safe_msg}", is_timeout: is_timeout)}

      {:error, err} ->
        raw_msg = if is_exception(err), do: Exception.message(err), else: Kernel.inspect(err)
        safe_msg = Redact.redact_api_key(raw_msg, api_key)
        {:error, Error.network("DoodStream HTTP error: #{safe_msg}", is_timeout: false)}
    end
  end

  defp normalize_body(nil), do: ""
  defp normalize_body(bin) when is_binary(bin), do: bin
  defp normalize_body(iodata) when is_list(iodata), do: IO.iodata_to_binary(iodata)
  defp normalize_body(other), do: to_string(other)

  defp extract_retry_after(%Req.Response{} = resp) do
    case Req.Response.get_header(resp, "retry-after") do
      [value | _] when is_binary(value) -> value
      _ -> nil
    end
  end
end

defimpl Inspect, for: DoodStreamSDK.Infrastructure.ReqTransport do
  def inspect(transport, _opts) do
    "#DoodStreamSDK.Infrastructure.ReqTransport<" <>
      "base_url: #{Kernel.inspect(transport.config.base_url)}, " <>
      "api_key: \"[REDACTED]\">"
  end
end
