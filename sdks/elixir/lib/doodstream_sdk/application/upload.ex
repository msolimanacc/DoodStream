defmodule DoodStreamSDK.Upload do
  @moduledoc """
  Dynamic upload server discovery, streaming multipart local uploads, and
  server-side file cloning.
  """

  alias DoodStreamSDK.Application.Validation
  alias DoodStreamSDK.Client
  alias DoodStreamSDK.Domain.ClonedFile
  alias DoodStreamSDK.Domain.MultipartUpload
  alias DoodStreamSDK.Domain.UploadedFile
  alias DoodStreamSDK.Error
  alias DoodStreamSDK.Infrastructure.Parsers

  @default_content_type "application/octet-stream"
  @stream_chunk_bytes 65_536

  @doc """
  Fetches the dynamic CDN upload server URL (`GET /upload/server`, idempotent read).
  """
  @spec server(Client.t()) :: {:ok, String.t()} | {:error, Error.t()}
  def server(%Client{} = client) do
    with {:ok, env} <- Client.get_envelope(client, "/upload/server", %{}, idempotent: true) do
      Parsers.parse_upload_server(env, client.config.api_key)
    end
  end

  @doc """
  Streams a local file from `path` using `File.stream!(path, 65_536)` without
  buffering the file into RAM.

  Because the path can be re-opened on each attempt, HTTP/API `429` responses
  are retried reusing the same `upload_server_url`. `5xx` responses are never
  retried on upload `POST`s.

  Options:
  - `:filename` - override multipart filename (defaults to `Path.basename(path)`)
  - `:content_type` - MIME type (defaults to `"application/octet-stream"`)
  - `:fld_id` - optional destination folder ID
  - `:upload_server_url` - pre-fetched upload server URL (calls `server/1` when omitted)
  """
  @spec upload_file_from_path(Client.t(), String.t(), keyword()) ::
          {:ok, UploadedFile.t()} | {:error, Error.t()}
  def upload_file_from_path(%Client{} = client, path, opts \\ []) when is_list(opts) do
    with {:ok, file_path} <- Validation.require_non_empty(path, "path"),
         :ok <- validate_readable_file(file_path),
         {:ok, filename} <- resolve_path_filename(file_path, Keyword.get(opts, :filename)) do
      factory = fn -> File.stream!(file_path, @stream_chunk_bytes) end

      upload_file_replayable(
        client,
        factory,
        filename,
        Keyword.put(opts, :filename, filename)
      )
    end
  end

  @doc """
  Streams a single-pass `Enumerable` of binary chunks as a non-replayable
  multipart `POST`. Never buffered into RAM and never retried on `429` or `5xx`.

  Options:
  - `:content_type` - MIME type (defaults to `"application/octet-stream"`)
  - `:fld_id` - optional destination folder ID
  - `:upload_server_url` - pre-fetched upload server URL (calls `server/1` when omitted)
  """
  @spec upload_file(Client.t(), Enumerable.t(), String.t(), keyword()) ::
          {:ok, UploadedFile.t()} | {:error, Error.t()}
  def upload_file(%Client{} = client, enumerable, filename, opts \\ []) when is_list(opts) do
    with :ok <- validate_enumerable(enumerable),
         {:ok, resolved_filename} <- Validation.require_non_empty(filename, "filename"),
         {:ok, fields} <- build_upload_fields(client.config.api_key, Keyword.get(opts, :fld_id)),
         {:ok, target_url} <- resolve_upload_url(client, Keyword.get(opts, :upload_server_url)) do
      content_type = resolve_content_type(Keyword.get(opts, :content_type))

      upload = %MultipartUpload{
        source: enumerable,
        filename: resolved_filename,
        content_type: content_type,
        replayable: false
      }

      with {:ok, env} <- Client.post_multipart_envelope(client, target_url, fields, upload) do
        Parsers.parse_uploaded_file(env, client.config.api_key)
      end
    end
  end

  @doc """
  Streams a multipart `POST` using a 0-arity `factory` function that returns a
  fresh `Enumerable` of binary chunks on each attempt.

  Retries only on HTTP/API `429`, reusing the same `upload_server_url`. Never
  retries on `5xx`.

  Options:
  - `:content_type` - MIME type (defaults to `"application/octet-stream"`)
  - `:fld_id` - optional destination folder ID
  - `:upload_server_url` - pre-fetched upload server URL (calls `server/1` when omitted)
  """
  @spec upload_file_replayable(Client.t(), (-> Enumerable.t()), String.t(), keyword()) ::
          {:ok, UploadedFile.t()} | {:error, Error.t()}
  def upload_file_replayable(%Client{} = client, factory, filename, opts \\ []) when is_list(opts) do
    with :ok <- validate_factory(factory),
         {:ok, resolved_filename} <- Validation.require_non_empty(filename, "filename"),
         {:ok, fields} <- build_upload_fields(client.config.api_key, Keyword.get(opts, :fld_id)),
         {:ok, target_url} <- resolve_upload_url(client, Keyword.get(opts, :upload_server_url)) do
      content_type = resolve_content_type(Keyword.get(opts, :content_type))

      upload = %MultipartUpload{
        source: factory,
        filename: resolved_filename,
        content_type: content_type,
        replayable: true
      }

      with {:ok, env} <- Client.post_multipart_envelope(client, target_url, fields, upload) do
        Parsers.parse_uploaded_file(env, client.config.api_key)
      end
    end
  end

  @doc """
  Clones an existing DoodStream file into the authenticated account
  (`GET /file/clone`, mutating — never retried on `5xx`).

  Options:
  - `:fld_id` - optional destination folder ID
  """
  @spec clone_file(Client.t(), String.t(), keyword()) ::
          {:ok, ClonedFile.t()} | {:error, Error.t()}
  def clone_file(%Client{} = client, file_code, opts \\ []) when is_list(opts) do
    with {:ok, code} <- Validation.require_non_empty(file_code, "file_code"),
         {:ok, query} <-
           Validation.put_optional_param(
             %{"file_code" => code},
             "fld_id",
             opts,
             :fld_id,
             &Validation.require_non_empty(&1, "fld_id")
           ),
         {:ok, env} <- Client.get_envelope(client, "/file/clone", query, idempotent: false) do
      Parsers.parse_cloned_file(env, client.config.api_key)
    end
  end

  defp validate_readable_file(file_path) do
    case File.stat(file_path) do
      {:ok, %File.Stat{type: :regular, access: access}} when access in [:read, :read_write] ->
        :ok

      _ ->
        {:error, Error.validation("path must reference a readable regular file.", field: "path")}
    end
  end

  defp resolve_path_filename(file_path, nil), do: Validation.require_non_empty(Path.basename(file_path), "filename")
  defp resolve_path_filename(_file_path, override), do: Validation.require_non_empty(override, "filename")

  defp validate_enumerable(enumerable) do
    if Enumerable.impl_for(enumerable) != nil do
      :ok
    else
      {:error, Error.validation("upload source must implement Enumerable.", field: "enumerable")}
    end
  end

  defp validate_factory(factory) when is_function(factory, 0), do: :ok

  defp validate_factory(_other) do
    {:error, Error.validation("factory must be a 0-arity function returning an Enumerable.", field: "factory")}
  end

  defp resolve_content_type(nil), do: @default_content_type
  defp resolve_content_type(ct), do: to_string(ct)

  defp resolve_upload_url(client, nil) do
    with {:ok, raw_url} <- server(client) do
      {:ok, append_bare_api_key(raw_url, client.config.api_key)}
    end
  end

  defp resolve_upload_url(client, upload_server_url) do
    with {:ok, raw_url} <- Validation.require_http_url(upload_server_url, "upload_server_url") do
      {:ok, append_bare_api_key(raw_url, client.config.api_key)}
    end
  end

  defp append_bare_api_key(raw_url, api_key) do
    base = String.trim_trailing(raw_url, "?")

    if String.contains?(base, "?") do
      base <> "&" <> api_key
    else
      base <> "?" <> api_key
    end
  end

  defp build_upload_fields(api_key, nil), do: {:ok, [{"api_key", api_key}]}

  defp build_upload_fields(api_key, fld_id) do
    with {:ok, valid_fld_id} <- Validation.require_non_empty(fld_id, "fld_id") do
      {:ok, [{"api_key", api_key}, {"fld_id", valid_fld_id}]}
    end
  end
end
