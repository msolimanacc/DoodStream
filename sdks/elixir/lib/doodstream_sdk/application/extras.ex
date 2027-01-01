defmodule DoodStreamSDK.Extras do
  @moduledoc """
  Pure, zero-network URL builders for DoodStream embed posters and remote
  subtitles.

  All builders accept a bare file code (`"abc123"`), a relative embed path
  (`"/e/abc123"`), a protocol-relative URL (`"//dood.re/e/abc123"`), or an
  absolute embed URL on any mirror host (`"https://dood.re/e/abc123"`), and
  rewrite the origin to the configured `embed_base_url` (default
  `"https://dood.so"`).
  """

  alias DoodStreamSDK.Application.Validation
  alias DoodStreamSDK.Client
  alias DoodStreamSDK.Domain.Config
  alias DoodStreamSDK.Domain.EmbedUrlOptions
  alias DoodStreamSDK.Domain.SubtitleTrack
  alias DoodStreamSDK.Error

  @doc """
  Extracts and validates a bare file code from a code, `/e/{code}`,
  `//{host}/e/{code}`, or `http(s)://{host}/e/{code}` mirror URL.

  Checks internal whitespace on the trimmed raw input BEFORE `URI.parse/1`,
  and rejects extra path segments, query strings, fragments, and non-`/e/`
  URLs.
  """
  @spec extract_file_code(String.t()) :: {:ok, String.t()} | {:error, Error.t()}
  def extract_file_code(file_code_or_embed_path) do
    with {:ok, raw} <- Validation.require_non_empty(file_code_or_embed_path, "file_code_or_embed_path") do
      if Regex.match?(~r/\s/, raw) do
        {:error,
         Error.validation(
           "file_code_or_embed_path must not contain whitespace.",
           field: "file_code_or_embed_path"
         )}
      else
        raw
        |> extract_raw_code()
        |> validate_extracted_code()
      end
    end
  end

  @doc """
  Builds `{embed_base_url}/e/{code}?c_poster={encoded}` using the default
  `embed_base_url` (`"https://dood.so"`).
  """
  @spec build_remote_splash_url(String.t(), String.t()) :: {:ok, String.t()} | {:error, Error.t()}
  def build_remote_splash_url(file_code_or_embed_path, poster_url) do
    build_remote_splash_url(Config.default_embed_base_url(), file_code_or_embed_path, poster_url)
  end

  @doc """
  Builds `{embed_base_url}/e/{code}?c_poster={encoded}` using the given
  `%DoodStreamSDK.Client{}` or `embed_base_url` string.
  """
  @spec build_remote_splash_url(Client.t() | String.t(), String.t(), String.t()) ::
          {:ok, String.t()} | {:error, Error.t()}
  def build_remote_splash_url(client_or_base, file_code_or_embed_path, poster_url) do
    with {:ok, base} <- resolve_embed_base(client_or_base),
         {:ok, code} <- extract_file_code(file_code_or_embed_path),
         {:ok, valid_poster} <- Validation.require_http_url(poster_url, "poster_url") do
      {:ok,
       "#{base}/e/#{Validation.encode_component(code)}?c_poster=#{Validation.encode_component(valid_poster)}"}
    end
  end

  @doc """
  Builds `{embed_base_url}/e/{code}?c1_file={encoded}&c1_label={encoded}...`
  using the default `embed_base_url` (`"https://dood.so"`).
  """
  @spec build_remote_subtitles_url(String.t(), [SubtitleTrack.t()]) ::
          {:ok, String.t()} | {:error, Error.t()}
  def build_remote_subtitles_url(file_code_or_embed_path, subtitles) do
    build_remote_subtitles_url(Config.default_embed_base_url(), file_code_or_embed_path, subtitles)
  end

  @doc """
  Builds `{embed_base_url}/e/{code}?c1_file={encoded}&c1_label={encoded}...`
  using the given `%DoodStreamSDK.Client{}` or `embed_base_url` string.
  """
  @spec build_remote_subtitles_url(Client.t() | String.t(), String.t(), [SubtitleTrack.t()]) ::
          {:ok, String.t()} | {:error, Error.t()}
  def build_remote_subtitles_url(client_or_base, file_code_or_embed_path, subtitles) do
    with {:ok, base} <- resolve_embed_base(client_or_base),
         {:ok, code} <- extract_file_code(file_code_or_embed_path),
         {:ok, query} <- build_subtitles_query(subtitles) do
      {:ok, "#{base}/e/#{Validation.encode_component(code)}?#{query}"}
    end
  end

  @doc """
  Builds `{embed_base_url}/e/{code}?subtitle_json={encoded}` using the default
  `embed_base_url` (`"https://dood.so"`).
  """
  @spec build_remote_subtitle_json_url(String.t(), String.t()) ::
          {:ok, String.t()} | {:error, Error.t()}
  def build_remote_subtitle_json_url(file_code_or_embed_path, subtitle_json_url) do
    build_remote_subtitle_json_url(Config.default_embed_base_url(), file_code_or_embed_path, subtitle_json_url)
  end

  @doc """
  Builds `{embed_base_url}/e/{code}?subtitle_json={encoded}` using the given
  `%DoodStreamSDK.Client{}` or `embed_base_url` string.
  """
  @spec build_remote_subtitle_json_url(Client.t() | String.t(), String.t(), String.t()) ::
          {:ok, String.t()} | {:error, Error.t()}
  def build_remote_subtitle_json_url(client_or_base, file_code_or_embed_path, subtitle_json_url) do
    with {:ok, base} <- resolve_embed_base(client_or_base),
         {:ok, code} <- extract_file_code(file_code_or_embed_path),
         {:ok, valid_json} <- Validation.require_http_url(subtitle_json_url, "subtitle_json_url") do
      {:ok,
       "#{base}/e/#{Validation.encode_component(code)}?subtitle_json=#{Validation.encode_component(valid_json)}"}
    end
  end

  @doc """
  Composable embed URL builder using the default `embed_base_url`
  (`"https://dood.so"`). Accepts an `%EmbedUrlOptions{}` struct or keyword list.
  """
  @spec build_embed_url(String.t(), EmbedUrlOptions.t() | keyword()) ::
          {:ok, String.t()} | {:error, Error.t()}
  def build_embed_url(file_code_or_embed_path, options) do
    build_embed_url(Config.default_embed_base_url(), file_code_or_embed_path, options)
  end

  @doc """
  Composable embed URL builder using the given `%DoodStreamSDK.Client{}` or
  `embed_base_url` string. Rejects simultaneous `:subtitles` and
  `:subtitle_json_url`.
  """
  @spec build_embed_url(Client.t() | String.t(), String.t(), EmbedUrlOptions.t() | keyword()) ::
          {:ok, String.t()} | {:error, Error.t()}
  def build_embed_url(client_or_base, file_code_or_embed_path, options) do
    with {:ok, base} <- resolve_embed_base(client_or_base),
         {:ok, code} <- extract_file_code(file_code_or_embed_path),
         {:ok, resolved} <- normalize_embed_options(options),
         :ok <- validate_mutually_exclusive(resolved),
         {:ok, params} <- build_embed_params(resolved) do
      url_base = "#{base}/e/#{Validation.encode_component(code)}"

      case params do
        [] -> {:ok, url_base}
        list -> {:ok, "#{url_base}?#{Enum.join(list, "&")}"}
      end
    end
  end

  defp resolve_embed_base(%Client{config: %Config{embed_base_url: base}}), do: {:ok, base}

  defp resolve_embed_base(embed_base_url) when is_binary(embed_base_url) do
    Config.normalize_base_url(embed_base_url, "embed_base_url")
  end

  defp resolve_embed_base(_other) do
    {:error, Error.validation("Expected a DoodStreamSDK.Client or embed_base_url string.", field: "embed_base_url")}
  end

  defp extract_raw_code(raw) do
    lower = String.downcase(raw)

    cond do
      String.starts_with?(lower, "http://") or String.starts_with?(lower, "https://") or
          String.starts_with?(raw, "//") ->
        candidate = if String.starts_with?(raw, "//"), do: "https:" <> raw, else: raw
        uri = URI.parse(candidate)
        scheme = if is_binary(uri.scheme), do: String.downcase(uri.scheme), else: ""
        path = uri.path || ""

        cond do
          not (scheme in ["http", "https"] and is_binary(uri.host) and uri.host != "") ->
            {:error, Error.validation("Invalid embed URL.", field: "file_code_or_embed_path")}

          not is_nil(uri.query) or not is_nil(uri.fragment) ->
            {:error,
             Error.validation(
               "Embed URL must not include a query string or fragment.",
               field: "file_code_or_embed_path"
             )}

          not String.starts_with?(path, "/e/") ->
            {:error,
             Error.validation(
               "Embed URL path must start with /e/.",
               field: "file_code_or_embed_path"
             )}

          true ->
            {:ok, path |> String.replace_prefix("/e/", "") |> String.replace_suffix("/", "")}
        end

      String.starts_with?(raw, "/e/") ->
        {:ok, raw |> String.replace_prefix("/e/", "") |> String.replace_suffix("/", "")}

      String.starts_with?(raw, "/") ->
        {:error,
         Error.validation(
           "Relative embed path must start with /e/.",
           field: "file_code_or_embed_path"
         )}

      true ->
        {:ok, String.replace_suffix(raw, "/", "")}
    end
  end

  defp validate_extracted_code({:error, _} = err), do: err

  defp validate_extracted_code({:ok, code}) do
    if code == "" or
         String.contains?(code, "/") or
         String.contains?(code, "?") or
         String.contains?(code, "#") or
         Regex.match?(~r/\s/, code) do
      {:error,
       Error.validation(
         "Could not extract a valid file code without extra path segments.",
         field: "file_code_or_embed_path"
       )}
    else
      {:ok, code}
    end
  end

  defp normalize_embed_options(%EmbedUrlOptions{} = opts), do: {:ok, opts}

  defp normalize_embed_options(opts) when is_list(opts) do
    if Keyword.keyword?(opts) do
      {:ok,
       %EmbedUrlOptions{
         poster_url: Keyword.get(opts, :poster_url),
         subtitles: Keyword.get(opts, :subtitles),
         subtitle_json_url: Keyword.get(opts, :subtitle_json_url)
       }}
    else
      {:error, Error.validation("options must be an EmbedUrlOptions struct or keyword list.", field: "options")}
    end
  end

  defp normalize_embed_options(_other) do
    {:error, Error.validation("options must be an EmbedUrlOptions struct or keyword list.", field: "options")}
  end

  defp validate_mutually_exclusive(%EmbedUrlOptions{subtitles: subs, subtitle_json_url: json_url})
       when not is_nil(subs) and not is_nil(json_url) do
    {:error,
     Error.validation(
       "subtitles and subtitle_json_url cannot both be specified at the same time.",
       field: "options"
     )}
  end

  defp validate_mutually_exclusive(_opts), do: :ok

  defp build_embed_params(%EmbedUrlOptions{} = opts) do
    with {:ok, poster_params} <-
           case opts.poster_url do
             nil ->
               {:ok, []}

             url ->
               with {:ok, valid_poster} <- Validation.require_http_url(url, "poster_url") do
                 {:ok, ["c_poster=#{Validation.encode_component(valid_poster)}"]}
               end
           end,
         {:ok, sub_params} <-
           cond do
             not is_nil(opts.subtitles) ->
               with {:ok, query} <- build_subtitles_query(opts.subtitles) do
                 {:ok, [query]}
               end

             not is_nil(opts.subtitle_json_url) ->
               with {:ok, valid_json} <- Validation.require_http_url(opts.subtitle_json_url, "subtitle_json_url") do
                 {:ok, ["subtitle_json=#{Validation.encode_component(valid_json)}"]}
               end

             true ->
               {:ok, []}
           end do
      {:ok, poster_params ++ sub_params}
    end
  end

  defp build_subtitles_query(subtitles) when is_list(subtitles) and subtitles != [] do
    subtitles
    |> Enum.with_index(1)
    |> Enum.reduce_while({:ok, []}, fn
      {%SubtitleTrack{file_url: file_url, label: label}, idx}, {:ok, acc} ->
        with {:ok, valid_url} <- Validation.require_http_url(file_url, "subtitles[#{idx - 1}].file_url"),
             {:ok, valid_label} <- Validation.require_non_empty(label, "subtitles[#{idx - 1}].label") do
          pair = [
            "c#{idx}_label=#{Validation.encode_component(valid_label)}",
            "c#{idx}_file=#{Validation.encode_component(valid_url)}"
          ]

          {:cont, {:ok, pair ++ acc}}
        else
          {:error, err} -> {:halt, {:error, err}}
        end

      {_other, idx}, _acc ->
        {:halt,
         {:error,
          Error.validation(
            "subtitles[#{idx - 1}] must be a %DoodStreamSDK.Domain.SubtitleTrack{}.",
            field: "subtitles[#{idx - 1}]"
          )}}
    end)
    |> case do
      {:ok, reversed} -> {:ok, reversed |> Enum.reverse() |> Enum.join("&")}
      {:error, err} -> {:error, err}
    end
  end

  defp build_subtitles_query(_other) do
    {:error, Error.validation("At least one SubtitleTrack is required.", field: "subtitles")}
  end
end
