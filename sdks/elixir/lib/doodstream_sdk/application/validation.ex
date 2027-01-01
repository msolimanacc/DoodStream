defmodule DoodStreamSDK.Application.Validation do
  @moduledoc """
  Shared client-side input validation helpers for application modules.
  """

  alias DoodStreamSDK.Error

  @date_regex ~r/\A(\d{4})-(\d{2})-(\d{2})\z/
  @created_timestamp_regex ~r/\A(\d{4})-(\d{2})-(\d{2}) (\d{2}):(\d{2}):(\d{2})\z/
  @non_neg_int_regex ~r/\A\d+\z/

  @spec require_non_empty(term(), String.t()) :: {:ok, String.t()} | {:error, Error.t()}
  def require_non_empty(value, field) when is_binary(value) do
    trimmed = String.trim(value)

    if trimmed == "" do
      {:error, Error.validation("#{field} must not be blank.", field: field)}
    else
      {:ok, trimmed}
    end
  end

  def require_non_empty(_value, field) do
    {:error, Error.validation("#{field} must be a non-empty string.", field: field)}
  end

  @spec require_http_url(term(), String.t()) :: {:ok, String.t()} | {:error, Error.t()}
  def require_http_url(value, field) do
    with {:ok, trimmed} <- require_non_empty(value, field) do
      if Regex.match?(~r/\s/, trimmed) do
        {:error, Error.validation("#{field} must not contain whitespace.", field: field)}
      else
        uri = URI.parse(trimmed)
        scheme = if is_binary(uri.scheme), do: String.downcase(uri.scheme), else: ""

        if scheme in ["http", "https"] and is_binary(uri.host) and uri.host != "" do
          {:ok, trimmed}
        else
          {:error, Error.validation("#{field} must be an absolute http or https URL.", field: field)}
        end
      end
    end
  end

  @spec require_positive_int(term(), String.t()) :: {:ok, pos_integer()} | {:error, Error.t()}
  def require_positive_int(value, _field) when is_integer(value) and value >= 1, do: {:ok, value}

  def require_positive_int(_value, field) do
    {:error, Error.validation("#{field} must be an integer >= 1.", field: field)}
  end

  @spec require_per_page(term(), String.t()) :: {:ok, pos_integer()} | {:error, Error.t()}
  def require_per_page(value, field \\ "per_page")

  def require_per_page(value, _field) when is_integer(value) and value >= 1 and value <= 200 do
    {:ok, value}
  end

  def require_per_page(_value, field) do
    {:error, Error.validation("#{field} must be an integer between 1 and 200.", field: field)}
  end

  @spec validate_date(term(), String.t()) :: {:ok, String.t()} | {:error, Error.t()}
  def validate_date(value, field) do
    with {:ok, trimmed} <- require_non_empty(value, field) do
      case Regex.run(@date_regex, trimmed) do
        [_all, y_s, m_s, d_s] ->
          with {:ok, _date} <- Date.new(String.to_integer(y_s), String.to_integer(m_s), String.to_integer(d_s)) do
            {:ok, trimmed}
          else
            _ -> {:error, Error.validation("#{field} is not a valid calendar date.", field: field)}
          end

        _ ->
          {:error, Error.validation("#{field} must be in YYYY-MM-DD format.", field: field)}
      end
    end
  end

  @doc """
  Validates a `created` filter as either strict calendar `"YYYY-MM-DD HH:MM:SS"`
  or a non-negative integer number of minutes ago.
  """
  @spec validate_created_filter(term()) :: {:ok, String.t()} | {:error, Error.t()}
  def validate_created_filter(value) when is_integer(value) do
    if value < 0 do
      {:error, Error.validation("created minutes must be >= 0.", field: "created")}
    else
      {:ok, Integer.to_string(value)}
    end
  end

  def validate_created_filter(value) do
    with {:ok, trimmed} <- require_non_empty(value, "created") do
      cond do
        Regex.match?(@non_neg_int_regex, trimmed) ->
          {:ok, trimmed}

        true ->
          case Regex.run(@created_timestamp_regex, trimmed) do
            [_all, y_s, mo_s, d_s, h_s, mi_s, s_s] ->
              with {:ok, _date} <-
                     Date.new(String.to_integer(y_s), String.to_integer(mo_s), String.to_integer(d_s)),
                   {:ok, _time} <-
                     Time.new(String.to_integer(h_s), String.to_integer(mi_s), String.to_integer(s_s)) do
                {:ok, trimmed}
              else
                _ -> {:error, Error.validation("created is not a valid calendar date/time.", field: "created")}
              end

            _ ->
              {:error,
               Error.validation(
                 "created must be 'YYYY-MM-DD HH:MM:SS' or a non-negative integer minutes ago.",
                 field: "created"
               )}
          end
      end
    end
  end

  @spec join_file_codes(String.t() | [String.t()], String.t()) ::
          {:ok, String.t()} | {:error, Error.t()}
  def join_file_codes(file_codes, field \\ "file_code")

  def join_file_codes(file_codes, field) when is_binary(file_codes) do
    require_non_empty(file_codes, field)
  end

  def join_file_codes(file_codes, field) when is_list(file_codes) and file_codes != [] do
    Enum.reduce_while(file_codes, {:ok, []}, fn code, {:ok, acc} ->
      case require_non_empty(code, field) do
        {:ok, trimmed} -> {:cont, {:ok, [trimmed | acc]}}
        {:error, err} -> {:halt, {:error, err}}
      end
    end)
    |> case do
      {:ok, reversed} -> {:ok, reversed |> Enum.reverse() |> Enum.join(",")}
      {:error, err} -> {:error, err}
    end
  end

  def join_file_codes(_other, field) do
    {:error, Error.validation("#{field} must be a non-empty string or non-empty list of strings.", field: field)}
  end

  @spec put_optional_param(map(), String.t(), keyword(), atom(), (term() -> {:ok, term()} | {:error, Error.t()})) ::
          {:ok, map()} | {:error, Error.t()}
  def put_optional_param(query, param_name, opts, opt_key, validator) do
    case Keyword.fetch(opts, opt_key) do
      :error ->
        {:ok, query}

      {:ok, nil} ->
        {:ok, query}

      {:ok, value} ->
        with {:ok, validated} <- validator.(value) do
          {:ok, Map.put(query, param_name, to_string(validated))}
        end
    end
  end

  @spec encode_component(term()) :: String.t()
  def encode_component(value) do
    value |> to_string() |> URI.encode(&URI.char_unreserved?/1)
  end
end
