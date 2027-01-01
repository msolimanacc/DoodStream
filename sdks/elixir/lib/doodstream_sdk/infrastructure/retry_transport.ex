defmodule DoodStreamSDK.Infrastructure.RetryTransport do
  @moduledoc """
  `HttpTransport` decorator enforcing optional per-attempt rate limiting and
  idempotency-safe retries with guarded `Retry-After` parsing.
  """

  @behaviour DoodStreamSDK.Domain.HttpTransport

  alias DoodStreamSDK.Domain.MultipartUpload
  alias DoodStreamSDK.Domain.RawResponse
  alias DoodStreamSDK.Domain.RetryPolicy
  alias DoodStreamSDK.Error
  alias DoodStreamSDK.Infrastructure.Parsers
  alias DoodStreamSDK.Infrastructure.Redact

  @month_prefixes %{
    "jan" => 1,
    "feb" => 2,
    "mar" => 3,
    "apr" => 4,
    "may" => 5,
    "jun" => 6,
    "jul" => 7,
    "aug" => 8,
    "sep" => 9,
    "oct" => 10,
    "nov" => 11,
    "dec" => 12
  }

  @type t :: %__MODULE__{
          inner: {module(), term()},
          policy: RetryPolicy.t(),
          rate_limiter: (-> term()) | nil,
          api_key: String.t(),
          sleep_fn: (non_neg_integer() -> term()),
          rng_fn: (-> float())
        }

  @enforce_keys [:inner, :policy, :api_key]
  defstruct [:inner, :policy, :rate_limiter, :api_key, :sleep_fn, :rng_fn]

  @spec new({module(), term()}, RetryPolicy.t(), String.t(), keyword()) :: t()
  def new(inner, %RetryPolicy{} = policy, api_key, opts \\ []) when is_binary(api_key) do
    %__MODULE__{
      inner: inner,
      policy: policy,
      rate_limiter: Keyword.get(opts, :rate_limiter),
      api_key: api_key,
      sleep_fn: Keyword.get(opts, :sleep_fn) || (&Process.sleep/1),
      rng_fn: Keyword.get(opts, :rng_fn) || (&:rand.uniform/0)
    }
  end

  @impl true
  def get(%__MODULE__{} = state, path, query, opts) do
    idempotent = Keyword.get(opts, :idempotent, false)
    do_get(state, path, query, opts, idempotent, 0)
  end

  @impl true
  def post_multipart(%__MODULE__{} = state, absolute_url, fields, %MultipartUpload{replayable: false} = upload, opts) do
    acquire_rate_limit(state)
    {mod, inner_state} = state.inner

    case mod.post_multipart(inner_state, absolute_url, fields, upload, opts) do
      {:ok, %RawResponse{} = resp} ->
        {:ok, resp}

      {:error, %Error{} = err} ->
        {:error, redact_error(err, state.api_key)}
    end
  end

  def post_multipart(%__MODULE__{} = state, absolute_url, fields, %MultipartUpload{replayable: true} = upload, opts) do
    do_post_replayable(state, absolute_url, fields, upload, opts, 0)
  end

  @doc """
  Parses a `Retry-After` header value as delta-seconds or RFC 7231 HTTP-date,
  returning milliseconds clamped to `max_retry_after_ms`, or `nil` when absent
  or invalid. Guards against `NaN`, `Inf`, `-Inf`, negative values, non-ASCII
  HTTP-date slicing, and float/integer overflow.
  """
  @spec parse_retry_after(term(), non_neg_integer()) :: non_neg_integer() | nil
  def parse_retry_after(nil, _max_retry_after_ms), do: nil

  def parse_retry_after(raw, max_retry_after_ms) do
    max_ms =
      if is_integer(max_retry_after_ms) and max_retry_after_ms >= 0 do
        max_retry_after_ms
      else
        0
      end

    trimmed = raw |> to_string() |> String.trim()

    cond do
      trimmed == "" ->
        nil

      contains_nan_or_inf?(trimmed) ->
        nil

      Regex.match?(~r/\A[+-]?(?:\d+(?:\.\d*)?|\.\d+)(?:[eE][+-]?\d+)?\z/, trimmed) ->
        parse_delta_seconds(trimmed, max_ms)

      true ->
        parse_http_date_ms(trimmed, max_ms)
    end
  end

  defp do_get(state, path, query, opts, idempotent, attempt) do
    acquire_rate_limit(state)
    {mod, inner_state} = state.inner

    case mod.get(inner_state, path, query, opts) do
      {:ok, %RawResponse{} = resp} ->
        rate_limited = rate_limited?(resp)
        retryable_5xx = idempotent and transient_5xx?(resp)

        if (rate_limited or retryable_5xx) and attempt < state.policy.max_retries do
          delay_ms = compute_backoff_ms(state, attempt, resp.retry_after)
          if delay_ms > 0, do: state.sleep_fn.(delay_ms)
          do_get(state, path, query, opts, idempotent, attempt + 1)
        else
          {:ok, resp}
        end

      {:error, %Error{type: :network} = err} ->
        if idempotent and attempt < state.policy.max_retries do
          delay_ms = compute_backoff_ms(state, attempt, nil)
          if delay_ms > 0, do: state.sleep_fn.(delay_ms)
          do_get(state, path, query, opts, idempotent, attempt + 1)
        else
          {:error, redact_error(err, state.api_key)}
        end

      {:error, %Error{} = err} ->
        {:error, redact_error(err, state.api_key)}
    end
  end

  defp do_post_replayable(state, absolute_url, fields, upload, opts, attempt) do
    acquire_rate_limit(state)
    {mod, inner_state} = state.inner

    case mod.post_multipart(inner_state, absolute_url, fields, upload, opts) do
      {:ok, %RawResponse{} = resp} ->
        # Retry ONLY 429 (HTTP or envelope) on replayable uploads; NEVER 5xx.
        if rate_limited?(resp) and attempt < state.policy.max_retries do
          delay_ms = compute_backoff_ms(state, attempt, resp.retry_after)
          if delay_ms > 0, do: state.sleep_fn.(delay_ms)
          do_post_replayable(state, absolute_url, fields, upload, opts, attempt + 1)
        else
          {:ok, resp}
        end

      {:error, %Error{} = err} ->
        {:error, redact_error(err, state.api_key)}
    end
  end

  defp acquire_rate_limit(%__MODULE__{rate_limiter: nil}), do: :ok
  defp acquire_rate_limit(%__MODULE__{rate_limiter: fun}) when is_function(fun, 0), do: fun.()

  defp rate_limited?(%RawResponse{status: 429}), do: true

  defp rate_limited?(%RawResponse{body: body}) do
    Parsers.extract_envelope_status(body) == 429
  end

  defp transient_5xx?(%RawResponse{status: status} = resp) when status >= 500 and status <= 599 do
    not rate_limited?(resp)
  end

  defp transient_5xx?(_resp), do: false

  defp redact_error(%Error{} = err, api_key) do
    safe_msg = Redact.redact_api_key(err.message, api_key)
    %Error{err | message: safe_msg}
  end

  defp compute_backoff_ms(state, attempt, retry_after_header) do
    case parse_retry_after(retry_after_header, state.policy.max_retry_after_ms) do
      nil ->
        compute_exponential_ms(state, attempt)

      delay_ms ->
        delay_ms
    end
  end

  defp compute_exponential_ms(state, attempt) do
    base = state.policy.base_delay_ms
    max_ms = state.policy.max_delay_ms

    if base <= 0 or max_ms <= 0 do
      0
    else
      raw_ms =
        if attempt >= 31 do
          max_ms * 1.0
        else
          base * :math.pow(2.0, attempt)
        end

      capped_ms = min(raw_ms, max_ms * 1.0)
      jitter = state.policy.jitter

      final_ms =
        if jitter > 0.0 do
          r = state.rng_fn.() |> clamp_float(0.0, 1.0)
          factor = 1.0 - jitter + 2.0 * jitter * r
          clamp_float(capped_ms * factor, 0.0, max_ms * 1.0)
        else
          capped_ms
        end

      if final_ms >= max_ms * 1.0, do: max_ms, else: round(final_ms)
    end
  end

  defp clamp_float(val, low, _high) when val < low, do: low
  defp clamp_float(val, _low, high) when val > high, do: high
  defp clamp_float(val, _low, _high), do: val * 1.0

  defp contains_nan_or_inf?(str) do
    lower = String.downcase(str)
    String.contains?(lower, "nan") or String.contains?(lower, "inf")
  end

  defp parse_delta_seconds(trimmed, max_ms) do
    if String.starts_with?(trimmed, "-") do
      nil
    else
      normalized = normalize_float_string(trimmed)
      max_secs = max_ms / 1000.0

      case Float.parse(normalized) do
        {secs, ""} ->
          cond do
            secs < 0.0 -> nil
            secs >= max_secs -> max_ms
            true -> round(secs * 1000.0)
          end

        :error ->
          if Regex.match?(~r/[eE]-/, normalized), do: 0, else: max_ms

        _partial ->
          nil
      end
    end
  end

  defp normalize_float_string(str) do
    with_leading = Regex.replace(~r/\A([+-]?)\./, str, fn _whole, sign -> "#{sign}0." end)
    Regex.replace(~r/\.([eE]|\z)/, with_leading, fn _whole, suffix -> ".0#{suffix}" end)
  end

  defp parse_http_date_ms(trimmed, max_ms) do
    if ascii_only?(trimmed) do
      case parse_http_date_unix(trimmed) do
        nil ->
          nil

        target_unix ->
          delta_secs = target_unix - System.os_time(:second)
          max_secs = div(max_ms, 1000)

          cond do
            delta_secs <= 0 ->
              0

            delta_secs > max_secs ->
              max_ms

            true ->
              min(delta_secs * 1000, max_ms)
          end
      end
    else
      nil
    end
  end

  defp parse_http_date_unix(input) do
    rest =
      case String.split(input, ",", parts: 2) do
        [_weekday, after_comma] -> String.trim(after_comma)
        [only] -> String.trim(only)
      end

    parts = String.split(rest)

    parsed =
      case parts do
        [a, b, c, d, e] ->
          if String.downcase(e) == "gmt" do
            # IMF-fixdate: "06 Nov 1994 08:49:37 GMT"
            {parse_uint(a), parse_month(b), parse_uint(c), d}
          else
            # ANSI C asctime(): "Nov  6 08:49:37 1994" (with leading weekday token)
            {parse_uint(c), parse_month(b), parse_uint(e), d}
          end

        [dmy, hms, tz] ->
          if String.downcase(tz) == "gmt" do
            case String.split(dmy, "-") do
              [day_s, month_s, year_s] ->
                year =
                  case parse_uint(year_s) do
                    y when is_integer(y) and y < 100 -> if y >= 70, do: y + 1900, else: y + 2000
                    y -> y
                  end

                {parse_uint(day_s), parse_month(month_s), year, hms}

              _ ->
                nil
            end
          else
            nil
          end

        _ ->
          nil
      end

    case parsed do
      {day, month, year, hms}
      when is_integer(day) and is_integer(month) and is_integer(year) and is_binary(hms) ->
        build_utc_unix(year, month, day, hms)

      _ ->
        nil
    end
  end

  defp build_utc_unix(year, month, day, hms) do
    with [h_s, m_s, s_s] <- String.split(hms, ":"),
         hour when is_integer(hour) <- parse_uint(h_s),
         min when is_integer(min) <- parse_uint(m_s),
         sec when is_integer(sec) <- parse_uint(s_s),
         {:ok, date} <- Date.new(year, month, day),
         {:ok, time} <- Time.new(hour, min, sec),
         {:ok, dt} <- DateTime.new(date, time, "Etc/UTC") do
      DateTime.to_unix(dt, :second)
    else
      _ -> nil
    end
  end

  defp parse_month(token) when is_binary(token) and byte_size(token) >= 3 do
    prefix = token |> binary_part(0, 3) |> String.downcase()
    Map.get(@month_prefixes, prefix)
  end

  defp parse_month(_token), do: nil

  defp parse_uint(token) when is_binary(token) do
    if Regex.match?(~r/\A\d+\z/, token) do
      String.to_integer(token)
    else
      nil
    end
  end

  defp parse_uint(_token), do: nil

  defp ascii_only?(<<>>), do: true
  defp ascii_only?(<<b, rest::binary>>) when b < 128, do: ascii_only?(rest)
  defp ascii_only?(_other), do: false
end

defimpl Inspect, for: DoodStreamSDK.Infrastructure.RetryTransport do
  def inspect(transport, _opts) do
    {inner_mod, _inner_state} = transport.inner

    "#DoodStreamSDK.Infrastructure.RetryTransport<" <>
      "inner: #{Atom.to_string(inner_mod)}, " <>
      "policy: #{Kernel.inspect(transport.policy)}, " <>
      "rate_limiter?: #{not is_nil(transport.rate_limiter)}, " <>
      "api_key: \"[REDACTED]\">"
  end
end
