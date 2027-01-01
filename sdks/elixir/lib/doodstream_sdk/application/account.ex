defmodule DoodStreamSDK.Account do
  @moduledoc """
  Account profile, earning statistics, and DMCA takedown list endpoints
  (3 idempotent `GET` operations).
  """

  alias DoodStreamSDK.Application.Validation
  alias DoodStreamSDK.Client
  alias DoodStreamSDK.Domain.AccountInfo
  alias DoodStreamSDK.Domain.AccountStat
  alias DoodStreamSDK.Domain.DmcaItem
  alias DoodStreamSDK.Error
  alias DoodStreamSDK.Infrastructure.Parsers

  @doc """
  Fetches account email, balance, storage usage/quota, and premium expiration
  (`GET /account/info`, idempotent read).
  """
  @spec info(Client.t()) :: {:ok, AccountInfo.t()} | {:error, Error.t()}
  def info(%Client{} = client) do
    with {:ok, env} <- Client.get_envelope(client, "/account/info", %{}, idempotent: true) do
      Parsers.parse_account_info(env, client.config.api_key)
    end
  end

  @doc """
  Fetches daily download, view, and earnings reports (`GET /account/stats`,
  idempotent read).

  Options:
  - `:last` - positive integer number of days
  - `:from_date` - calendar date in `"YYYY-MM-DD"` format
  - `:to_date` - calendar date in `"YYYY-MM-DD"` format
  """
  @spec stats(Client.t(), keyword()) :: {:ok, [AccountStat.t()]} | {:error, Error.t()}
  def stats(%Client{} = client, opts \\ []) when is_list(opts) do
    with {:ok, q1} <-
           Validation.put_optional_param(%{}, "last", opts, :last, &Validation.require_positive_int(&1, "last")),
         {:ok, q2} <-
           Validation.put_optional_param(q1, "from_date", opts, :from_date, &Validation.validate_date(&1, "from_date")),
         {:ok, query} <-
           Validation.put_optional_param(q2, "to_date", opts, :to_date, &Validation.validate_date(&1, "to_date")),
         {:ok, env} <- Client.get_envelope(client, "/account/stats", query, idempotent: true) do
      Parsers.parse_account_stats(env, client.config.api_key)
    end
  end

  @doc """
  Lists videos disabled under DMCA takedown notices (`GET /dmca/list`,
  idempotent read).

  Options:
  - `:per_page` - positive integer (upstream default is `500`)
  - `:page` - positive integer page number
  """
  @spec dmca_list(Client.t(), keyword()) :: {:ok, [DmcaItem.t()]} | {:error, Error.t()}
  def dmca_list(%Client{} = client, opts \\ []) when is_list(opts) do
    with {:ok, q1} <-
           Validation.put_optional_param(
             %{},
             "per_page",
             opts,
             :per_page,
             &Validation.require_positive_int(&1, "per_page")
           ),
         {:ok, query} <-
           Validation.put_optional_param(q1, "page", opts, :page, &Validation.require_positive_int(&1, "page")),
         {:ok, env} <- Client.get_envelope(client, "/dmca/list", query, idempotent: true) do
      Parsers.parse_dmca_list(env, client.config.api_key)
    end
  end
end
