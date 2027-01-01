defmodule DoodStreamSDK.Files do
  @moduledoc """
  File listing, status checks, metadata, images, rename, move, and search
  endpoints (7 `GET` operations).
  """

  alias DoodStreamSDK.Application.Validation
  alias DoodStreamSDK.Client
  alias DoodStreamSDK.Domain.FileImageItem
  alias DoodStreamSDK.Domain.FileInfoItem
  alias DoodStreamSDK.Domain.FileListItem
  alias DoodStreamSDK.Domain.FileListPage
  alias DoodStreamSDK.Domain.FileStatusItem
  alias DoodStreamSDK.Error
  alias DoodStreamSDK.Infrastructure.Parsers

  @doc """
  Lists files in the account (`GET /file/list`, idempotent read).

  Options:
  - `:page` - positive integer page number
  - `:per_page` - integer in `1..200`
  - `:fld_id` - optional folder ID filter
  - `:created` - strict calendar `"YYYY-MM-DD HH:MM:SS"` or non-negative integer minutes ago
  """
  @spec list(Client.t(), keyword()) :: {:ok, FileListPage.t()} | {:error, Error.t()}
  def list(%Client{} = client, opts \\ []) when is_list(opts) do
    with {:ok, q1} <-
           Validation.put_optional_param(%{}, "page", opts, :page, &Validation.require_positive_int(&1, "page")),
         {:ok, q2} <-
           Validation.put_optional_param(q1, "per_page", opts, :per_page, &Validation.require_per_page(&1, "per_page")),
         {:ok, q3} <-
           Validation.put_optional_param(q2, "fld_id", opts, :fld_id, &Validation.require_non_empty(&1, "fld_id")),
         {:ok, query} <-
           Validation.put_optional_param(q3, "created", opts, :created, &Validation.validate_created_filter/1),
         {:ok, env} <- Client.get_envelope(client, "/file/list", query, idempotent: true) do
      Parsers.parse_file_list_page(env, client.config.api_key)
    end
  end

  @doc """
  Checks availability status for one or more file codes (`GET /file/check`,
  idempotent read). Accepts a string or non-empty list of strings.
  """
  @spec check(Client.t(), String.t() | [String.t()]) ::
          {:ok, [FileStatusItem.t()]} | {:error, Error.t()}
  def check(%Client{} = client, file_codes) do
    with {:ok, joined} <- Validation.join_file_codes(file_codes),
         {:ok, env} <- Client.get_envelope(client, "/file/check", %{"file_code" => joined}, idempotent: true) do
      Parsers.parse_file_check(env, client.config.api_key)
    end
  end

  @doc """
  Retrieves detailed metadata for one or more file codes (`GET /file/info`,
  idempotent read). Accepts a string or non-empty list of strings.
  """
  @spec info(Client.t(), String.t() | [String.t()]) ::
          {:ok, [FileInfoItem.t()]} | {:error, Error.t()}
  def info(%Client{} = client, file_codes) do
    with {:ok, joined} <- Validation.join_file_codes(file_codes),
         {:ok, env} <- Client.get_envelope(client, "/file/info", %{"file_code" => joined}, idempotent: true) do
      Parsers.parse_file_info(env, client.config.api_key)
    end
  end

  @doc """
  Retrieves snapshot, thumbnail, and splash image URLs for one or more file
  codes (`GET /file/image`, idempotent read). Accepts a string or non-empty
  list of strings.
  """
  @spec images(Client.t(), String.t() | [String.t()]) ::
          {:ok, [FileImageItem.t()]} | {:error, Error.t()}
  def images(%Client{} = client, file_codes) do
    with {:ok, joined} <- Validation.join_file_codes(file_codes),
         {:ok, env} <- Client.get_envelope(client, "/file/image", %{"file_code" => joined}, idempotent: true) do
      Parsers.parse_file_images(env, client.config.api_key)
    end
  end

  @doc """
  Updates the title of an existing video (`GET /file/rename`, mutating — never
  retried on `5xx`).
  """
  @spec rename(Client.t(), String.t(), String.t()) :: {:ok, boolean()} | {:error, Error.t()}
  def rename(%Client{} = client, file_code, title) do
    with {:ok, code} <- Validation.require_non_empty(file_code, "file_code"),
         {:ok, valid_title} <- Validation.require_non_empty(title, "title"),
         {:ok, env} <-
           Client.get_envelope(
             client,
             "/file/rename",
             %{"file_code" => code, "title" => valid_title},
             idempotent: false
           ) do
      Parsers.parse_bool_result(env, client.config.api_key)
    end
  end

  @doc """
  Moves an existing video into folder `fld_id` (use `"0"` for root;
  `GET /file/move`, mutating — never retried on `5xx`).
  """
  @spec move(Client.t(), String.t(), String.t()) :: {:ok, boolean()} | {:error, Error.t()}
  def move(%Client{} = client, file_code, fld_id) do
    with {:ok, code} <- Validation.require_non_empty(file_code, "file_code"),
         {:ok, valid_fld_id} <- Validation.require_non_empty(fld_id, "fld_id"),
         {:ok, env} <-
           Client.get_envelope(
             client,
             "/file/move",
             %{"file_code" => code, "fld_id" => valid_fld_id},
             idempotent: false
           ) do
      Parsers.parse_bool_result(env, client.config.api_key)
    end
  end

  @doc """
  Searches videos matching `search_term` (`GET /search/videos`, idempotent read).
  """
  @spec search(Client.t(), String.t()) :: {:ok, [FileListItem.t()]} | {:error, Error.t()}
  def search(%Client{} = client, search_term) do
    with {:ok, term} <- Validation.require_non_empty(search_term, "search_term"),
         {:ok, env} <- Client.get_envelope(client, "/search/videos", %{"search_term" => term}, idempotent: true) do
      Parsers.parse_search_videos(env, client.config.api_key)
    end
  end
end
