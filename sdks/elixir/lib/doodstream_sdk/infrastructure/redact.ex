defmodule DoodStreamSDK.Infrastructure.Redact do
  @moduledoc """
  Secret-redaction and multipart header sanitization helpers.
  """

  @redacted_placeholder "[REDACTED]"
  @default_snippet_max_len 300

  @doc """
  Redacts API keys from arbitrary text across:
  1. Exact key occurrences (raw, form-encoded, and `%20`-encoded),
  2. JSON `"api_key"` / `"key"` string values (preserving closing quote),
  3. Query/form `api_key=...` / `key=...` pairs,
  4. Bare `?{api_key}` segments (preserving trailing `&` or delimiter).
  """
  @spec redact_api_key(term(), String.t() | nil) :: String.t()
  def redact_api_key(nil, _api_key), do: ""

  def redact_api_key(input, api_key) do
    str =
      case input do
        bin when is_binary(bin) -> ensure_valid_utf8(bin)
        other -> other |> to_string() |> ensure_valid_utf8()
      end

    if str == "" do
      ""
    else
      str
      |> redact_exact_key(api_key)
      |> redact_json_keys()
      |> redact_form_keys()
      |> redact_bare_query_token()
    end
  end

  @doc """
  Redacts secrets BEFORE trimming and truncating to `max_len` graphemes.
  """
  @spec create_snippet(term(), String.t() | nil, pos_integer()) :: String.t()
  def create_snippet(body, api_key, max_len \\ @default_snippet_max_len)

  def create_snippet(nil, _api_key, _max_len), do: ""

  def create_snippet(body, api_key, max_len) do
    limit = if is_integer(max_len) and max_len > 0, do: max_len, else: @default_snippet_max_len
    redacted = body |> redact_api_key(api_key) |> String.trim()

    cond do
      redacted == "" ->
        ""

      String.length(redacted) > limit ->
        String.slice(redacted, 0, limit) <> "..."

      true ->
        redacted
    end
  end

  @doc """
  Strips ASCII control characters (`0x00..0x1F`, `0x7F`), including CR and LF.
  """
  @spec strip_control_chars(term()) :: String.t()
  def strip_control_chars(value) do
    value
    |> to_string()
    |> ensure_valid_utf8()
    |> String.replace(~r/[\x00-\x1f\x7f]/, "")
  end

  @doc """
  Strips ASCII control characters (including CR/LF) and escapes `\\` before `"`.
  """
  @spec escape_multipart_filename(term()) :: String.t()
  def escape_multipart_filename(name) do
    name
    |> strip_control_chars()
    |> String.replace("\\", "\\\\")
    |> String.replace("\"", "\\\"")
  end

  @doc """
  Strips ASCII control characters (CR, LF, NUL, etc.) from multipart `Content-Type` values.
  Falls back to `"application/octet-stream"` when empty after sanitization.
  """
  @spec sanitize_content_type(term()) :: String.t()
  def sanitize_content_type(content_type) do
    case content_type |> strip_control_chars() |> String.trim() do
      "" -> "application/octet-stream"
      cleaned -> cleaned
    end
  end

  @doc """
  Strips CR and LF characters from multipart text form values.
  """
  @spec sanitize_form_value(term()) :: String.t()
  def sanitize_form_value(value) do
    value
    |> to_string()
    |> ensure_valid_utf8()
    |> String.replace(~r/[\r\n]/, "")
  end

  defp redact_exact_key(str, api_key) when is_binary(api_key) and api_key != "" do
    encoded = URI.encode_www_form(api_key)
    encoded_20 = String.replace(encoded, "+", "%20")

    str
    |> String.replace(api_key, @redacted_placeholder)
    |> maybe_replace(encoded, api_key)
    |> maybe_replace_20(encoded_20, encoded, api_key)
  end

  defp redact_exact_key(str, _api_key), do: str

  defp maybe_replace(str, encoded, api_key) when encoded != api_key do
    String.replace(str, encoded, @redacted_placeholder)
  end

  defp maybe_replace(str, _encoded, _api_key), do: str

  defp maybe_replace_20(str, encoded_20, encoded, api_key)
       when encoded_20 != encoded and encoded_20 != api_key do
    String.replace(str, encoded_20, @redacted_placeholder)
  end

  defp maybe_replace_20(str, _encoded_20, _encoded, _api_key), do: str

  defp redact_json_keys(input) do
    Regex.replace(~r/"(api_key|key)"(\s*:\s*")((?:\\.|[^"\\])*)"/i, input, fn _whole, k, sep, _val ->
      "\"#{k}\"#{sep}#{@redacted_placeholder}\""
    end)
  end

  defp redact_form_keys(input) do
    Regex.replace(~r/(^|[\s,;&?])(api_key|key)=([^\s&"'#,]+)/i, input, fn _whole, prefix, k, _val ->
      "#{prefix}#{k}=#{@redacted_placeholder}"
    end)
  end

  defp redact_bare_query_token(input) do
    Regex.replace(~r/\?([^=&\s"'#]+)(?=[&\s"'#]|\z)/, input, fn _whole, _token ->
      "?#{@redacted_placeholder}"
    end)
  end

  defp ensure_valid_utf8(binary) when is_binary(binary) do
    if String.valid?(binary) do
      binary
    else
      do_sanitize_utf8(binary, [])
    end
  end

  defp do_sanitize_utf8(<<>>, acc), do: acc |> Enum.reverse() |> IO.iodata_to_binary()

  defp do_sanitize_utf8(bin, acc) do
    case :unicode.characters_to_binary(bin, :utf8, :utf8) do
      valid when is_binary(valid) ->
        [valid | acc] |> Enum.reverse() |> IO.iodata_to_binary()

      {:error, good, <<_bad, rest::binary>>} ->
        do_sanitize_utf8(rest, ["\uFFFD", good | acc])

      {:error, good, _rest} ->
        ["\uFFFD", good | acc] |> Enum.reverse() |> IO.iodata_to_binary()

      {:incomplete, good, _rest} ->
        ["\uFFFD", good | acc] |> Enum.reverse() |> IO.iodata_to_binary()
    end
  end
end
