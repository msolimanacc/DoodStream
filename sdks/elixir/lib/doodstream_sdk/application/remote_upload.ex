defmodule DoodStreamSDK.RemoteUpload do
  @moduledoc """
  Remote URL upload queuing, status tracking, slot quotas, and queue maintenance
  actions (5 `GET` endpoints + convenience helpers).
  """

  alias DoodStreamSDK.Application.Validation
  alias DoodStreamSDK.Client
  alias DoodStreamSDK.Domain.RemoteUploadActionResult
  alias DoodStreamSDK.Domain.RemoteUploadAddResult
  alias DoodStreamSDK.Domain.RemoteUploadItem
  alias DoodStreamSDK.Domain.RemoteUploadSlots
  alias DoodStreamSDK.Error
  alias DoodStreamSDK.Infrastructure.Parsers

  @doc """
  Queues a remote video URL for upload (`GET /upload/url`, mutating — never
  retried on `5xx`).

  Options:
  - `:fld_id` - optional destination folder ID
  - `:new_title` - optional title override
  """
  @spec add(Client.t(), String.t(), keyword()) ::
          {:ok, RemoteUploadAddResult.t()} | {:error, Error.t()}
  def add(%Client{} = client, url, opts \\ []) when is_list(opts) do
    with {:ok, valid_url} <- Validation.require_http_url(url, "url"),
         {:ok, q1} <-
           Validation.put_optional_param(
             %{"url" => valid_url},
             "fld_id",
             opts,
             :fld_id,
             &Validation.require_non_empty(&1, "fld_id")
           ),
         query = put_optional_raw(q1, "new_title", Keyword.get(opts, :new_title)),
         {:ok, env} <- Client.get_envelope(client, "/upload/url", query, idempotent: false) do
      Parsers.parse_remote_upload_add(env, client.config.api_key)
    end
  end

  @doc """
  Lists queued and active remote uploads (`GET /urlupload/list`, idempotent read).
  """
  @spec list(Client.t()) :: {:ok, [RemoteUploadItem.t()]} | {:error, Error.t()}
  def list(%Client{} = client) do
    with {:ok, env} <- Client.get_envelope(client, "/urlupload/list", %{}, idempotent: true) do
      Parsers.parse_remote_upload_list(env, client.config.api_key)
    end
  end

  @doc """
  Retrieves the status of a specific remote upload (`GET /urlupload/status`,
  idempotent read).
  """
  @spec status(Client.t(), String.t()) :: {:ok, [RemoteUploadItem.t()]} | {:error, Error.t()}
  def status(%Client{} = client, file_code) do
    with {:ok, code} <- Validation.require_non_empty(file_code, "file_code"),
         {:ok, env} <- Client.get_envelope(client, "/urlupload/status", %{"file_code" => code}, idempotent: true) do
      Parsers.parse_remote_upload_list(env, client.config.api_key)
    end
  end

  @doc """
  Retrieves total and currently used remote upload slots (`GET /urlupload/slots`,
  idempotent read).
  """
  @spec slots(Client.t()) :: {:ok, RemoteUploadSlots.t()} | {:error, Error.t()}
  def slots(%Client{} = client) do
    with {:ok, env} <- Client.get_envelope(client, "/urlupload/slots", %{}, idempotent: true) do
      Parsers.parse_remote_upload_slots(env, client.config.api_key)
    end
  end

  @doc """
  Performs one or more remote upload queue actions (`GET /urlupload/actions`,
  mutating — never retried on `5xx`).

  Options:
  - `:restart_errors` - boolean or `0`/`1`
  - `:clear_errors` - boolean or `0`/`1`
  - `:clear_all` - boolean or `0`/`1`
  - `:delete_code` - non-empty file code to delete
  """
  @spec perform_actions(Client.t(), keyword()) ::
          {:ok, RemoteUploadActionResult.t()} | {:error, Error.t()}
  def perform_actions(%Client{} = client, opts \\ []) when is_list(opts) do
    with {:ok, q1} <- Validation.put_optional_param(%{}, "restart_errors", opts, :restart_errors, &flag_param/1),
         {:ok, q2} <- Validation.put_optional_param(q1, "clear_errors", opts, :clear_errors, &flag_param/1),
         {:ok, q3} <- Validation.put_optional_param(q2, "clear_all", opts, :clear_all, &flag_param/1),
         {:ok, query} <-
           Validation.put_optional_param(
             q3,
             "delete_code",
             opts,
             :delete_code,
             &Validation.require_non_empty(&1, "delete_code")
           ),
         {:ok, env} <- Client.get_envelope(client, "/urlupload/actions", query, idempotent: false) do
      Parsers.parse_remote_upload_action(env, client.config.api_key)
    end
  end

  @spec restart_errors(Client.t()) :: {:ok, RemoteUploadActionResult.t()} | {:error, Error.t()}
  def restart_errors(%Client{} = client), do: perform_actions(client, restart_errors: true)

  @spec clear_errors(Client.t()) :: {:ok, RemoteUploadActionResult.t()} | {:error, Error.t()}
  def clear_errors(%Client{} = client), do: perform_actions(client, clear_errors: true)

  @spec clear_all(Client.t()) :: {:ok, RemoteUploadActionResult.t()} | {:error, Error.t()}
  def clear_all(%Client{} = client), do: perform_actions(client, clear_all: true)

  @spec delete_transfer(Client.t(), String.t()) ::
          {:ok, RemoteUploadActionResult.t()} | {:error, Error.t()}
  def delete_transfer(%Client{} = client, file_code) do
    perform_actions(client, delete_code: file_code)
  end

  defp put_optional_raw(query, _key, nil), do: query
  defp put_optional_raw(query, key, value), do: Map.put(query, key, to_string(value))

  defp flag_param(true), do: {:ok, "1"}
  defp flag_param(1), do: {:ok, "1"}
  defp flag_param(false), do: {:ok, "0"}
  defp flag_param(0), do: {:ok, "0"}

  defp flag_param(_other) do
    {:error, Error.validation("Action flag must be boolean or 0/1.", field: "action_flag")}
  end
end
