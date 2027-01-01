defmodule DoodStreamSDK.Infrastructure.Parsers do
  @moduledoc """
  Strict JSON envelope and domain model parsers built on Elixir's standard
  `JSON` module (Elixir 1.18+ / OTP 27+).
  """

  alias DoodStreamSDK.Domain.AccountInfo
  alias DoodStreamSDK.Domain.AccountStat
  alias DoodStreamSDK.Domain.ClonedFile
  alias DoodStreamSDK.Domain.DmcaItem
  alias DoodStreamSDK.Domain.FileImageItem
  alias DoodStreamSDK.Domain.FileInfoItem
  alias DoodStreamSDK.Domain.FileListItem
  alias DoodStreamSDK.Domain.FileListPage
  alias DoodStreamSDK.Domain.FileStatusItem
  alias DoodStreamSDK.Domain.FolderCreateResult
  alias DoodStreamSDK.Domain.FolderItem
  alias DoodStreamSDK.Domain.FolderListResult
  alias DoodStreamSDK.Domain.RawResponse
  alias DoodStreamSDK.Domain.RemoteUploadActionResult
  alias DoodStreamSDK.Domain.RemoteUploadAddResult
  alias DoodStreamSDK.Domain.RemoteUploadItem
  alias DoodStreamSDK.Domain.RemoteUploadSlots
  alias DoodStreamSDK.Domain.UploadedFile
  alias DoodStreamSDK.Error
  alias DoodStreamSDK.Infrastructure.Redact
  alias DoodStreamSDK.Infrastructure.RetryTransport

  @auth_failure_phrases ["invalid key", "invalid api key", "wrong auth"]
  @status_override_allowlist [401, 403, 404, 429]
  @default_max_retry_after_ms 60_000

  @doc """
  Extracts an integer envelope `status` from a raw JSON body, or `nil` when
  absent or not valid JSON.
  """
  @spec extract_envelope_status(binary() | nil) :: integer() | nil
  def extract_envelope_status(nil), do: nil
  def extract_envelope_status(""), do: nil

  def extract_envelope_status(body) when is_binary(body) do
    case JSON.decode(body) do
      {:ok, map} when is_map(map) ->
        parse_optional_status(Map.get(map, "status"))

      _ ->
        nil
    end
  end

  def extract_envelope_status(_other), do: nil

  @doc """
  Validates HTTP status and JSON envelope according to Milestone 2 parity rules.
  """
  @spec parse_envelope(RawResponse.t(), keyword()) :: {:ok, map()} | {:error, Error.t()}
  def parse_envelope(%RawResponse{} = response, opts) do
    api_key = Keyword.fetch!(opts, :api_key)
    max_retry_after_ms = Keyword.get(opts, :max_retry_after_ms, @default_max_retry_after_ms)
    http_status = response.status
    is_2xx = http_status >= 200 and http_status <= 299
    snippet = Redact.create_snippet(response.body, api_key)

    parsed =
      if is_binary(response.body) and response.body != "" do
        case JSON.decode(response.body) do
          {:ok, map} when is_map(map) -> map
          _ -> nil
        end
      else
        nil
      end

    case parsed do
      nil ->
        handle_non_json(http_status, response.retry_after, snippet, max_retry_after_ms)

      envelope ->
        handle_json_envelope(envelope, http_status, is_2xx, response.retry_after, snippet, api_key, max_retry_after_ms)
    end
  end

  # --- Domain parsers ---

  @spec parse_account_info(map(), String.t()) :: {:ok, AccountInfo.t()} | {:error, Error.t()}
  def parse_account_info(envelope, api_key) do
    with {:ok, res} <- require_map(Map.get(envelope, "result"), "result", envelope, api_key),
         {:ok, email} <- require_string(res, "email", envelope, api_key),
         {:ok, balance} <- require_string(res, "balance", envelope, api_key),
         {:ok, storage_used} <- parse_int64(Map.get(res, "storage_used"), "storage_used", envelope, api_key),
         {:ok, {storage_left, is_unlimited}} <- parse_storage_left(Map.get(res, "storage_left"), envelope, api_key) do
      raw_expire =
        case Map.get(res, "premim_expire") do
          nil -> Map.get(res, "premium_expire")
          "" -> Map.get(res, "premium_expire")
          value -> value
        end

      {:ok,
       %AccountInfo{
         email: email,
         balance: balance,
         storage_used: storage_used,
         storage_left: storage_left,
         is_storage_unlimited: is_unlimited,
         premium_expire: nullable_timestamp(raw_expire)
       }}
    end
  end

  @spec parse_account_stats(map(), String.t()) :: {:ok, [AccountStat.t()]} | {:error, Error.t()}
  def parse_account_stats(envelope, api_key) do
    case Map.get(envelope, "result") do
      nil ->
        {:ok, []}

      empty when is_map(empty) and map_size(empty) == 0 ->
        {:ok, []}

      items when is_list(items) ->
        map_items(items, fn item ->
          with {:ok, h} <- require_map(item, "result[]", envelope, api_key),
               {:ok, day} <- require_string(h, "day", envelope, api_key),
               {:ok, views} <- parse_int64(Map.get(h, "views"), "views", envelope, api_key),
               {:ok, downloads} <- parse_int64(Map.get(h, "downloads"), "downloads", envelope, api_key),
               {:ok, profit_views} <- require_string(h, "profit_views", envelope, api_key),
               {:ok, profit_total} <- require_string(h, "profit_total", envelope, api_key) do
            {:ok,
             %AccountStat{
               day: day,
               views: views,
               downloads: downloads,
               profit_views: profit_views,
               profit_total: profit_total
             }}
          end
        end)

      _other ->
        {:error,
         shape_error(
           "Expected array, null, or empty object for account/stats result.",
           envelope,
           api_key
         )}
    end
  end

  @spec parse_dmca_list(map(), String.t()) :: {:ok, [DmcaItem.t()]} | {:error, Error.t()}
  def parse_dmca_list(envelope, api_key) do
    with {:ok, items} <- require_list_or_nil(Map.get(envelope, "result"), "result", envelope, api_key) do
      map_items(items, fn item ->
        with {:ok, h} <- require_map(item, "result[]", envelope, api_key),
             {:ok, file_code} <- first_present_string(h, ["file_code", "filecode"], envelope, api_key),
             {:ok, fld_id} <- first_present_string(h, ["fld_id", "folder_id"], envelope, api_key),
             {:ok, protected_download} <-
               first_present_string(h, ["protected_download", "protected_dl"], envelope, api_key),
             {:ok, protected_embed} <- require_string(h, "protected_embed", envelope, api_key),
             {:ok, reported_on} <- require_string(h, "reported_on", envelope, api_key),
             {:ok, disabled_on} <- require_string(h, "disabled_on", envelope, api_key) do
          {:ok,
           %DmcaItem{
             file_code: file_code,
             fld_id: fld_id,
             protected_download: protected_download,
             protected_embed: protected_embed,
             reported_on: reported_on,
             disabled_on: disabled_on
           }}
        end
      end)
    end
  end

  @spec parse_upload_server(map(), String.t()) :: {:ok, String.t()} | {:error, Error.t()}
  def parse_upload_server(envelope, api_key) do
    require_string(envelope, "result", envelope, api_key, allow_empty: false)
  end

  @spec parse_uploaded_file(map(), String.t()) :: {:ok, UploadedFile.t()} | {:error, Error.t()}
  def parse_uploaded_file(envelope, api_key) do
    with {:ok, items} <- require_list_or_nil(Map.get(envelope, "result"), "result", envelope, api_key),
         {:ok, first} <- require_non_empty_first(items, envelope, api_key),
         {:ok, h} <- require_map(first, "result[0]", envelope, api_key),
         {:ok, file_code} <- first_present_string(h, ["filecode", "file_code"], envelope, api_key),
         {:ok, title} <- require_string(h, "title", envelope, api_key),
         {:ok, status} <- parse_int64(Map.get(h, "status"), "status", envelope, api_key),
         {:ok, size} <- parse_int64(Map.get(h, "size"), "size", envelope, api_key),
         {:ok, length} <- parse_int64(Map.get(h, "length"), "length", envelope, api_key),
         {:ok, canplay} <- parse_bool(Map.get(h, "canplay"), "canplay", envelope, api_key),
         {:ok, download_url} <- require_string(h, "download_url", envelope, api_key),
         {:ok, single_img} <- require_string(h, "single_img", envelope, api_key),
         {:ok, splash_img} <- require_string(h, "splash_img", envelope, api_key),
         {:ok, protected_embed} <- require_string(h, "protected_embed", envelope, api_key),
         {:ok, protected_download} <-
           first_present_string(h, ["protected_dl", "protected_download"], envelope, api_key),
         {:ok, uploaded} <- require_string(h, "uploaded", envelope, api_key) do
      {:ok,
       %UploadedFile{
         file_code: file_code,
         title: title,
         status: status,
         size: size,
         length: length,
         canplay: canplay,
         download_url: download_url,
         single_img: single_img,
         splash_img: splash_img,
         protected_embed: protected_embed,
         protected_download: protected_download,
         uploaded: uploaded
       }}
    end
  end

  @spec parse_cloned_file(map(), String.t()) :: {:ok, ClonedFile.t()} | {:error, Error.t()}
  def parse_cloned_file(envelope, api_key) do
    with {:ok, h} <- require_map(Map.get(envelope, "result"), "result", envelope, api_key),
         {:ok, file_code} <- first_present_string(h, ["filecode", "file_code"], envelope, api_key),
         {:ok, embed_url} <- require_string(h, "embed_url", envelope, api_key),
         {:ok, download_url} <- require_string(h, "download_url", envelope, api_key),
         {:ok, protected_embed} <- require_string(h, "protected_embed", envelope, api_key),
         {:ok, protected_download} <-
           first_present_string(h, ["protected_download", "protected_dl"], envelope, api_key) do
      {:ok,
       %ClonedFile{
         file_code: file_code,
         embed_url: embed_url,
         download_url: download_url,
         protected_embed: protected_embed,
         protected_download: protected_download
       }}
    end
  end

  @spec parse_remote_upload_add(map(), String.t()) ::
          {:ok, RemoteUploadAddResult.t()} | {:error, Error.t()}
  def parse_remote_upload_add(envelope, api_key) do
    with {:ok, res} <- require_map(Map.get(envelope, "result"), "result", envelope, api_key),
         {:ok, file_code} <- first_present_string(res, ["filecode", "file_code"], envelope, api_key),
         {:ok, total_slots} <- parse_int64(Map.get(envelope, "total_slots"), "total_slots", envelope, api_key),
         {:ok, used_slots} <- parse_int64(Map.get(envelope, "used_slots"), "used_slots", envelope, api_key) do
      new_title =
        case Map.get(envelope, "new_title") do
          s when is_binary(s) -> s
          _ -> ""
        end

      {:ok,
       %RemoteUploadAddResult{
         file_code: file_code,
         new_title: new_title,
         total_slots: total_slots,
         used_slots: used_slots
       }}
    end
  end

  @spec parse_remote_upload_list(map(), String.t()) ::
          {:ok, [RemoteUploadItem.t()]} | {:error, Error.t()}
  def parse_remote_upload_list(envelope, api_key) do
    with {:ok, items} <- require_list_or_nil(Map.get(envelope, "result"), "result", envelope, api_key) do
      map_items(items, fn item ->
        with {:ok, h} <- require_map(item, "result[]", envelope, api_key),
             {:ok, file_code} <- first_present_string(h, ["file_code", "filecode"], envelope, api_key),
             {:ok, folder_id} <- first_present_string(h, ["folder_id", "fld_id"], envelope, api_key),
             {:ok, remote_url} <- require_string(h, "remote_url", envelope, api_key),
             {:ok, status} <- require_string(h, "status", envelope, api_key),
             {:ok, bytes_downloaded} <-
               parse_int64(Map.get(h, "bytes_downloaded"), "bytes_downloaded", envelope, api_key),
             {:ok, bytes_total} <- parse_int64(Map.get(h, "bytes_total"), "bytes_total", envelope, api_key),
             {:ok, created} <- require_string(h, "created", envelope, api_key) do
          {:ok,
           %RemoteUploadItem{
             file_code: file_code,
             folder_id: folder_id,
             remote_url: remote_url,
             status: status,
             bytes_downloaded: bytes_downloaded,
             bytes_total: bytes_total,
             created: created
           }}
        end
      end)
    end
  end

  @spec parse_remote_upload_slots(map(), String.t()) ::
          {:ok, RemoteUploadSlots.t()} | {:error, Error.t()}
  def parse_remote_upload_slots(envelope, api_key) do
    with {:ok, total_slots} <- parse_int64(Map.get(envelope, "total_slots"), "total_slots", envelope, api_key),
         {:ok, used_slots} <- parse_int64(Map.get(envelope, "used_slots"), "used_slots", envelope, api_key) do
      {:ok, %RemoteUploadSlots{total_slots: total_slots, used_slots: used_slots}}
    end
  end

  @spec parse_remote_upload_action(map(), String.t()) ::
          {:ok, RemoteUploadActionResult.t()} | {:error, Error.t()}
  def parse_remote_upload_action(envelope, api_key) do
    with {:ok, msg} <- require_string(envelope, "msg", envelope, api_key),
         {:ok, status} <- parse_int64(Map.get(envelope, "status"), "status", envelope, api_key) do
      {:ok,
       %RemoteUploadActionResult{
         msg: msg,
         status: status,
         server_time: nullable_timestamp(Map.get(envelope, "server_time"))
       }}
    end
  end

  @spec parse_folder_create(map(), String.t()) ::
          {:ok, FolderCreateResult.t()} | {:error, Error.t()}
  def parse_folder_create(envelope, api_key) do
    with {:ok, res} <- require_map(Map.get(envelope, "result"), "result", envelope, api_key),
         {:ok, fld_id} <- first_present_string(res, ["fld_id", "folder_id"], envelope, api_key) do
      {:ok, %FolderCreateResult{fld_id: fld_id}}
    end
  end

  @spec parse_bool_result(map(), String.t()) :: {:ok, boolean()} | {:error, Error.t()}
  def parse_bool_result(envelope, api_key) do
    parse_bool(Map.get(envelope, "result"), "result", envelope, api_key)
  end

  @spec parse_folder_list(map(), String.t()) ::
          {:ok, FolderListResult.t()} | {:error, Error.t()}
  def parse_folder_list(envelope, api_key) do
    with {:ok, res} <- require_map(Map.get(envelope, "result"), "result", envelope, api_key),
         {:ok, raw_folders} <- require_list_or_nil(Map.get(res, "folders"), "result.folders", envelope, api_key),
         {:ok, raw_files} <- require_list_or_nil(Map.get(res, "files"), "result.files", envelope, api_key),
         {:ok, folders} <-
           map_items(raw_folders, fn item ->
             with {:ok, h} <- require_map(item, "folders[]", envelope, api_key),
                  {:ok, name} <- require_string(h, "name", envelope, api_key),
                  {:ok, code} <- require_string(h, "code", envelope, api_key),
                  {:ok, fld_id} <- first_present_string(h, ["fld_id", "folder_id"], envelope, api_key) do
               {:ok, %FolderItem{name: name, code: code, fld_id: fld_id}}
             end
           end),
         {:ok, files} <- map_items(raw_files, &parse_file_list_item(&1, envelope, api_key)) do
      {:ok, %FolderListResult{folders: folders, files: files}}
    end
  end

  @spec parse_file_list_page(map(), String.t()) :: {:ok, FileListPage.t()} | {:error, Error.t()}
  def parse_file_list_page(envelope, api_key) do
    with {:ok, res} <- require_map(Map.get(envelope, "result"), "result", envelope, api_key),
         {:ok, raw_files} <- require_list_or_nil(Map.get(res, "files"), "result.files", envelope, api_key),
         {:ok, total_pages} <- parse_int64(Map.get(res, "total_pages"), "total_pages", envelope, api_key),
         {:ok, results} <- parse_int64(Map.get(res, "results"), "results", envelope, api_key),
         {:ok, results_total} <- parse_int64(Map.get(res, "results_total"), "results_total", envelope, api_key),
         {:ok, files} <- map_items(raw_files, &parse_file_list_item(&1, envelope, api_key)) do
      {:ok,
       %FileListPage{
         total_pages: total_pages,
         results: results,
         results_total: results_total,
         files: files
       }}
    end
  end

  @spec parse_file_check(map(), String.t()) :: {:ok, [FileStatusItem.t()]} | {:error, Error.t()}
  def parse_file_check(envelope, api_key) do
    with {:ok, items} <- require_list_or_nil(Map.get(envelope, "result"), "result", envelope, api_key) do
      map_items(items, fn item ->
        with {:ok, h} <- require_map(item, "result[]", envelope, api_key),
             {:ok, file_code} <- first_present_string(h, ["filecode", "file_code"], envelope, api_key),
             {:ok, status} <- require_string(h, "status", envelope, api_key) do
          {:ok, %FileStatusItem{file_code: file_code, status: status}}
        end
      end)
    end
  end

  @spec parse_file_info(map(), String.t()) :: {:ok, [FileInfoItem.t()]} | {:error, Error.t()}
  def parse_file_info(envelope, api_key) do
    with {:ok, items} <- require_list_or_nil(Map.get(envelope, "result"), "result", envelope, api_key) do
      map_items(items, fn item ->
        with {:ok, h} <- require_map(item, "result[]", envelope, api_key),
             {:ok, file_code} <- first_present_string(h, ["filecode", "file_code"], envelope, api_key),
             {:ok, title} <- require_string(h, "title", envelope, api_key),
             {:ok, status} <- parse_int64(Map.get(h, "status"), "status", envelope, api_key),
             {:ok, size} <- parse_int64(Map.get(h, "size"), "size", envelope, api_key),
             {:ok, length} <- parse_int64(Map.get(h, "length"), "length", envelope, api_key),
             {:ok, views} <- parse_int64(Map.get(h, "views"), "views", envelope, api_key),
             {:ok, canplay} <- parse_bool(Map.get(h, "canplay"), "canplay", envelope, api_key),
             {:ok, single_img} <- require_string(h, "single_img", envelope, api_key),
             {:ok, splash_img} <- require_string(h, "splash_img", envelope, api_key),
             {:ok, protected_embed} <- require_string(h, "protected_embed", envelope, api_key),
             {:ok, protected_download} <-
               first_present_string(h, ["protected_dl", "protected_download"], envelope, api_key),
             {:ok, uploaded} <- require_string(h, "uploaded", envelope, api_key) do
          {:ok,
           %FileInfoItem{
             file_code: file_code,
             title: title,
             status: status,
             size: size,
             length: length,
             views: views,
             canplay: canplay,
             single_img: single_img,
             splash_img: splash_img,
             protected_embed: protected_embed,
             protected_download: protected_download,
             uploaded: uploaded,
             last_view: nullable_timestamp(Map.get(h, "last_view"))
           }}
        end
      end)
    end
  end

  @spec parse_file_images(map(), String.t()) :: {:ok, [FileImageItem.t()]} | {:error, Error.t()}
  def parse_file_images(envelope, api_key) do
    with {:ok, items} <- require_list_or_nil(Map.get(envelope, "result"), "result", envelope, api_key) do
      map_items(items, fn item ->
        with {:ok, h} <- require_map(item, "result[]", envelope, api_key),
             {:ok, file_code} <- first_present_string(h, ["filecode", "file_code"], envelope, api_key),
             {:ok, title} <- require_string(h, "title", envelope, api_key),
             {:ok, status} <- parse_int64(Map.get(h, "status"), "status", envelope, api_key),
             {:ok, single_img} <- require_string(h, "single_img", envelope, api_key),
             {:ok, thumb_img} <- require_string(h, "thumb_img", envelope, api_key),
             {:ok, splash_img} <- require_string(h, "splash_img", envelope, api_key) do
          {:ok,
           %FileImageItem{
             file_code: file_code,
             title: title,
             status: status,
             single_img: single_img,
             thumb_img: thumb_img,
             splash_img: splash_img
           }}
        end
      end)
    end
  end

  @spec parse_search_videos(map(), String.t()) :: {:ok, [FileListItem.t()]} | {:error, Error.t()}
  def parse_search_videos(envelope, api_key) do
    case Map.get(envelope, "result") do
      nil ->
        {:ok, []}

      empty when is_map(empty) and map_size(empty) == 0 ->
        {:ok, []}

      str when is_binary(str) ->
        lower = str |> String.trim() |> String.downcase()

        if lower in ["", "true", "false"] do
          {:ok, []}
        else
          {:error, shape_error("Unexpected string for search/videos result.", envelope, api_key)}
        end

      items when is_list(items) ->
        map_items(items, &parse_file_list_item(&1, envelope, api_key))

      _other ->
        {:error,
         shape_error(
           "Expected array, empty/boolean string, empty object, or null for search/videos result.",
           envelope,
           api_key
         )}
    end
  end

  # --- Envelope helpers ---

  defp handle_non_json(http_status, _retry_after_header, snippet, _max_retry_after_ms)
       when http_status in [401, 403] do
    {:error,
     Error.authentication(
       "DoodStream API returned non-JSON response (HTTP #{http_status}): #{snippet}",
       status: http_status,
       http_status: http_status,
       snippet: snippet
     )}
  end

  defp handle_non_json(404, _retry_after_header, snippet, _max_retry_after_ms) do
    {:error,
     Error.not_found(
       "DoodStream API returned non-JSON response (HTTP 404): #{snippet}",
       status: 404,
       http_status: 404,
       snippet: snippet
     )}
  end

  defp handle_non_json(429, retry_after_header, snippet, max_retry_after_ms) do
    retry_after = RetryTransport.parse_retry_after(retry_after_header, max_retry_after_ms)

    {:error,
     Error.rate_limit(
       "DoodStream API rate limited (HTTP 429): #{snippet}",
       status: 429,
       http_status: 429,
       snippet: snippet,
       retry_after: retry_after
     )}
  end

  defp handle_non_json(http_status, _retry_after_header, snippet, _max_retry_after_ms) do
    {:error,
     Error.api(
       "DoodStream API returned non-JSON response (HTTP #{http_status}): #{snippet}",
       status: nil,
       http_status: http_status,
       snippet: snippet
     )}
  end

  defp handle_json_envelope(envelope, http_status, is_2xx, retry_after_header, snippet, api_key, max_retry_after_ms) do
    msg =
      case Map.get(envelope, "msg") do
        s when is_binary(s) -> s
        _ -> nil
      end

    server_time =
      case Map.get(envelope, "server_time") do
        s when is_binary(s) -> s
        _ -> nil
      end

    raw_status = Map.get(envelope, "status")
    env_status = parse_optional_status(raw_status)

    cond do
      not is_2xx ->
        effective_status =
          if is_integer(env_status) and env_status in @status_override_allowlist do
            env_status
          else
            http_status
          end

        {:error,
         build_mapped_error(
           effective_status,
           http_status,
           msg,
           server_time,
           snippet,
           api_key,
           retry_after_header,
           max_retry_after_ms
         )}

      is_nil(raw_status) ->
        if auth_failure_message?(msg) do
          safe_msg = Redact.redact_api_key(msg || "Authentication failed", api_key)

          {:error,
           Error.authentication(
             "DoodStream authentication error: #{safe_msg}",
             status: 403,
             http_status: http_status,
             server_time: server_time,
             snippet: snippet,
             api_message: safe_msg
           )}
        else
          safe_msg = if is_binary(msg), do: Redact.redact_api_key(msg, api_key), else: nil

          {:error,
           Error.api(
             "DoodStream API envelope missing required status field (HTTP #{http_status}): #{snippet}",
             status: nil,
             http_status: http_status,
             server_time: server_time,
             snippet: snippet,
             api_message: safe_msg
           )}
        end

      is_nil(env_status) ->
        safe_msg = if is_binary(msg), do: Redact.redact_api_key(msg, api_key), else: nil

        {:error,
         Error.api(
           "DoodStream API envelope has invalid status field (HTTP #{http_status}): #{snippet}",
           status: nil,
           http_status: http_status,
           server_time: server_time,
           snippet: snippet,
           api_message: safe_msg
         )}

      env_status != 200 ->
        {:error,
         build_mapped_error(
           env_status,
           http_status,
           msg,
           server_time,
           snippet,
           api_key,
           retry_after_header,
           max_retry_after_ms
         )}

      true ->
        {:ok, envelope}
    end
  end

  defp auth_failure_message?(msg) when is_binary(msg) do
    lower = String.downcase(msg)
    Enum.any?(@auth_failure_phrases, &String.contains?(lower, &1))
  end

  defp auth_failure_message?(_msg), do: false

  defp build_mapped_error(
         effective_status,
         http_status,
         msg,
         server_time,
         snippet,
         api_key,
         retry_after_header,
         max_retry_after_ms
       ) do
    safe_msg = if is_binary(msg), do: Redact.redact_api_key(msg, api_key), else: nil
    detail = safe_msg || snippet

    case effective_status do
      status when status in [401, 403] ->
        Error.authentication(
          "DoodStream authentication error (#{status}): #{detail}",
          status: status,
          http_status: http_status,
          server_time: server_time,
          snippet: snippet,
          api_message: safe_msg
        )

      429 ->
        retry_after = RetryTransport.parse_retry_after(retry_after_header, max_retry_after_ms)

        Error.rate_limit(
          "DoodStream rate limit exceeded (429): #{detail}",
          status: 429,
          http_status: http_status,
          server_time: server_time,
          snippet: snippet,
          api_message: safe_msg,
          retry_after: retry_after
        )

      404 ->
        Error.not_found(
          "DoodStream resource not found (404): #{detail}",
          status: 404,
          http_status: http_status,
          server_time: server_time,
          snippet: snippet,
          api_message: safe_msg
        )

      status ->
        Error.api(
          "DoodStream API error (status=#{status}, http=#{http_status}): #{detail}",
          status: status,
          http_status: http_status,
          server_time: server_time,
          snippet: snippet,
          api_message: safe_msg
        )
    end
  end

  # --- Scalar & shape helpers ---

  defp parse_file_list_item(item, envelope, api_key) do
    with {:ok, h} <- require_map(item, "files[]", envelope, api_key),
         {:ok, file_code} <- first_present_string(h, ["file_code", "filecode"], envelope, api_key),
         {:ok, title} <- require_string(h, "title", envelope, api_key),
         {:ok, fld_id} <- first_present_string(h, ["fld_id", "folder_id"], envelope, api_key),
         {:ok, download_url} <- require_string(h, "download_url", envelope, api_key),
         {:ok, single_img} <- require_string(h, "single_img", envelope, api_key),
         {:ok, canplay} <- parse_bool(Map.get(h, "canplay"), "canplay", envelope, api_key),
         {:ok, length} <- parse_int64(Map.get(h, "length"), "length", envelope, api_key),
         {:ok, views} <- parse_int64(Map.get(h, "views"), "views", envelope, api_key),
         {:ok, uploaded} <- require_string(h, "uploaded", envelope, api_key),
         {:ok, is_public} <- parse_bool(Map.get(h, "public"), "public", envelope, api_key) do
      {:ok,
       %FileListItem{
         file_code: file_code,
         title: title,
         fld_id: fld_id,
         download_url: download_url,
         single_img: single_img,
         canplay: canplay,
         length: length,
         views: views,
         uploaded: uploaded,
         is_public: is_public
       }}
    end
  end

  defp parse_storage_left(raw, envelope, api_key) do
    if is_binary(raw) and raw |> String.trim() |> String.downcase() == "unlimited" do
      {:ok, {nil, true}}
    else
      with {:ok, bytes} <- parse_int64(raw, "storage_left", envelope, api_key) do
        {:ok, {bytes, false}}
      end
    end
  end

  defp parse_optional_status(value) when is_integer(value), do: value

  defp parse_optional_status(value) when is_binary(value) do
    trimmed = String.trim(value)

    if Regex.match?(~r/\A\d+\z/, trimmed) do
      String.to_integer(trimmed)
    else
      nil
    end
  end

  defp parse_optional_status(_value), do: nil

  defp parse_int64(value, _field, _envelope, _api_key) when is_integer(value), do: {:ok, value}

  defp parse_int64(value, field, envelope, api_key) when is_binary(value) do
    trimmed = String.trim(value)

    if Regex.match?(~r/\A-?\d+\z/, trimmed) do
      {:ok, String.to_integer(trimmed)}
    else
      {:error, shape_error("Expected integer or numeric string for #{field}.", envelope, api_key)}
    end
  end

  defp parse_int64(_value, field, envelope, api_key) do
    {:error, shape_error("Expected integer or numeric string for #{field}.", envelope, api_key)}
  end

  defp parse_bool(value, _field, _envelope, _api_key) when is_boolean(value), do: {:ok, value}
  defp parse_bool(1, _field, _envelope, _api_key), do: {:ok, true}
  defp parse_bool(0, _field, _envelope, _api_key), do: {:ok, false}

  defp parse_bool(value, field, envelope, api_key) when is_binary(value) do
    case value |> String.trim() |> String.downcase() do
      "true" -> {:ok, true}
      "1" -> {:ok, true}
      "false" -> {:ok, false}
      "0" -> {:ok, false}
      _ -> {:error, shape_error("Expected boolean flag for #{field}.", envelope, api_key)}
    end
  end

  defp parse_bool(_value, field, envelope, api_key) do
    {:error, shape_error("Expected boolean flag for #{field}.", envelope, api_key)}
  end

  defp require_string(map, key, envelope, api_key, opts \\ []) do
    allow_empty = Keyword.get(opts, :allow_empty, true)

    case Map.get(map, key) do
      val when is_binary(val) ->
        if allow_empty or val != "" do
          {:ok, val}
        else
          {:error, shape_error("Expected non-empty string for #{key}.", envelope, api_key)}
        end

      _ ->
        {:error, shape_error("Expected string for #{key}.", envelope, api_key)}
    end
  end

  defp first_present_string(map, keys, envelope, api_key) do
    case Enum.find_value(keys, fn key ->
           case Map.get(map, key) do
             val when is_binary(val) -> val
             _ -> nil
           end
         end) do
      nil ->
        {:error, shape_error("Expected string for one of #{Enum.join(keys, "/")}.", envelope, api_key)}

      val ->
        {:ok, val}
    end
  end

  defp require_map(value, _field, _envelope, _api_key) when is_map(value), do: {:ok, value}

  defp require_map(_value, field, envelope, api_key) do
    {:error, shape_error("Expected object for #{field}.", envelope, api_key)}
  end

  defp require_list_or_nil(nil, _field, _envelope, _api_key), do: {:ok, []}
  defp require_list_or_nil(value, _field, _envelope, _api_key) when is_list(value), do: {:ok, value}

  defp require_list_or_nil(_value, field, envelope, api_key) do
    {:error, shape_error("Expected array or null for #{field}.", envelope, api_key)}
  end

  defp require_non_empty_first([first | _rest], _envelope, _api_key), do: {:ok, first}

  defp require_non_empty_first([], envelope, api_key) do
    {:error, shape_error("Expected non-empty result array for upload response.", envelope, api_key)}
  end

  defp nullable_timestamp(nil), do: nil
  defp nullable_timestamp(""), do: nil
  defp nullable_timestamp(val) when is_binary(val), do: val
  defp nullable_timestamp(val), do: to_string(val)

  defp map_items(items, fun) do
    Enum.reduce_while(items, {:ok, []}, fn item, {:ok, acc} ->
      case fun.(item) do
        {:ok, mapped} -> {:cont, {:ok, [mapped | acc]}}
        {:error, err} -> {:halt, {:error, err}}
      end
    end)
    |> case do
      {:ok, reversed} -> {:ok, Enum.reverse(reversed)}
      {:error, err} -> {:error, err}
    end
  end

  defp shape_error(message, envelope, api_key) do
    encoded =
      try do
        JSON.encode!(envelope)
      rescue
        _ -> ""
      end

    snippet = Redact.create_snippet(encoded, api_key)

    Error.api(
      "#{message} Body: #{snippet}",
      status: parse_optional_status(Map.get(envelope, "status")),
      snippet: snippet
    )
  end
end
