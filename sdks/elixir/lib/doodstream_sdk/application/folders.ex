defmodule DoodStreamSDK.Folders do
  @moduledoc """
  Folder creation, renaming, and listing endpoints (3 `GET` operations).
  """

  alias DoodStreamSDK.Application.Validation
  alias DoodStreamSDK.Client
  alias DoodStreamSDK.Domain.FolderCreateResult
  alias DoodStreamSDK.Domain.FolderListResult
  alias DoodStreamSDK.Error
  alias DoodStreamSDK.Infrastructure.Parsers

  @doc """
  Creates a folder at the root level or under `:parent_id` (`GET /folder/create`,
  mutating — never retried on `5xx`).
  """
  @spec create(Client.t(), String.t(), keyword()) ::
          {:ok, FolderCreateResult.t()} | {:error, Error.t()}
  def create(%Client{} = client, name, opts \\ []) when is_list(opts) do
    with {:ok, valid_name} <- Validation.require_non_empty(name, "name"),
         {:ok, query} <-
           Validation.put_optional_param(
             %{"name" => valid_name},
             "parent_id",
             opts,
             :parent_id,
             &Validation.require_non_empty(&1, "parent_id")
           ),
         {:ok, env} <- Client.get_envelope(client, "/folder/create", query, idempotent: false) do
      Parsers.parse_folder_create(env, client.config.api_key)
    end
  end

  @doc """
  Renames an existing folder (`GET /folder/rename`, mutating — never retried on
  `5xx`). Returns `{:ok, true | false}` normalized from JSON boolean or string.
  """
  @spec rename(Client.t(), String.t(), String.t()) :: {:ok, boolean()} | {:error, Error.t()}
  def rename(%Client{} = client, fld_id, name) do
    with {:ok, valid_fld_id} <- Validation.require_non_empty(fld_id, "fld_id"),
         {:ok, valid_name} <- Validation.require_non_empty(name, "name"),
         {:ok, env} <-
           Client.get_envelope(
             client,
             "/folder/rename",
             %{"fld_id" => valid_fld_id, "name" => valid_name},
             idempotent: false
           ) do
      Parsers.parse_bool_result(env, client.config.api_key)
    end
  end

  @doc """
  Lists child folders (and optionally files) inside `fld_id` (`GET /folder/list`,
  idempotent read).

  Options:
  - `:fld_id` - folder ID (defaults to `"0"` for root)
  - `:only_folders` - boolean or `0`/`1` (encoded as `"1"` or `"0"`)
  """
  @spec list(Client.t(), keyword()) :: {:ok, FolderListResult.t()} | {:error, Error.t()}
  def list(%Client{} = client, opts \\ []) when is_list(opts) do
    raw_fld_id = Keyword.get(opts, :fld_id, "0")

    with {:ok, valid_fld_id} <- Validation.require_non_empty(raw_fld_id, "fld_id"),
         {:ok, query} <-
           Validation.put_optional_param(
             %{"fld_id" => valid_fld_id},
             "only_folders",
             opts,
             :only_folders,
             &flag_param/1
           ),
         {:ok, env} <- Client.get_envelope(client, "/folder/list", query, idempotent: true) do
      Parsers.parse_folder_list(env, client.config.api_key)
    end
  end

  defp flag_param(true), do: {:ok, "1"}
  defp flag_param(1), do: {:ok, "1"}
  defp flag_param(false), do: {:ok, "0"}
  defp flag_param(0), do: {:ok, "0"}

  defp flag_param(_other) do
    {:error, Error.validation("only_folders must be a boolean or 0/1.", field: "only_folders")}
  end
end
