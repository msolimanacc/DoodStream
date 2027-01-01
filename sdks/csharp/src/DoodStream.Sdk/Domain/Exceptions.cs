using System.Text.RegularExpressions;

namespace DoodStream.Sdk.Domain;

/// <summary>
/// Base exception for all errors raised by the DoodStream SDK.
/// </summary>
public partial class DoodStreamException : Exception
{
    internal const string RedactedMarker = "[REDACTED]";

    /// <summary>
    /// Initializes a new instance of <see cref="DoodStreamException"/>.
    /// </summary>
    /// <param name="message">The error message (sensitive query/form API keys are redacted).</param>
    /// <param name="innerException">The optional underlying exception.</param>
    public DoodStreamException(string message, Exception? innerException = null)
        : base(RedactPatterns(message), innerException)
    {
    }

    internal static string RedactPatterns(string? input)
    {
        if (string.IsNullOrEmpty(input))
        {
            return string.Empty;
        }

        var result = QueryKeyRegex().Replace(input, $"$1{RedactedMarker}");
        result = JsonApiKeyRegex().Replace(result, $"$1{RedactedMarker}$2");
        result = UploadQueryTokenRegex().Replace(result, $"$1{RedactedMarker}");
        return result;
    }

    [GeneratedRegex(@"((?:[?&]|\b)(?:key|api_key)=)([^&\s""'<>]+)", RegexOptions.IgnoreCase)]
    private static partial Regex QueryKeyRegex();

    [GeneratedRegex(@"(""(?:api_key|key)""\s*:\s*"")([^""]+)("")", RegexOptions.IgnoreCase)]
    private static partial Regex JsonApiKeyRegex();

    [GeneratedRegex(@"(https?://[^\s""'?<>]+/upload/[^\s""'?<>]*\?)([^&\s""'=<>]+)", RegexOptions.IgnoreCase)]
    private static partial Regex UploadQueryTokenRegex();
}

/// <summary>
/// Exception thrown when caller-supplied arguments fail local validation before any HTTP call.
/// </summary>
public sealed class ValidationException : DoodStreamException
{
    /// <summary>
    /// Initializes a new instance of <see cref="ValidationException"/>.
    /// </summary>
    public ValidationException(string message, Exception? innerException = null)
        : base(message, innerException)
    {
    }
}

/// <summary>
/// Exception thrown when authentication fails due to a missing or invalid API key (HTTP or API 401/403).
/// </summary>
public sealed class AuthenticationException : DoodStreamException
{
    /// <summary>
    /// Gets the HTTP or envelope status code associated with the authentication error, if known.
    /// </summary>
    public int? Status { get; }

    /// <summary>
    /// Gets the server-supplied error message, if available.
    /// </summary>
    public string? ApiMessage { get; }

    /// <summary>
    /// Gets the raw <c>server_time</c> value returned by the API, if available.
    /// </summary>
    public string? ServerTime { get; }

    /// <summary>
    /// Initializes a new instance of <see cref="AuthenticationException"/>.
    /// </summary>
    public AuthenticationException(
        string message,
        int? status = null,
        string? apiMessage = null,
        string? serverTime = null,
        Exception? innerException = null)
        : base(message, innerException)
    {
        Status = status;
        ApiMessage = apiMessage is null ? null : RedactPatterns(apiMessage);
        ServerTime = serverTime;
    }
}

/// <summary>
/// Exception thrown when the API rejects a request with rate limiting (HTTP or API 429).
/// </summary>
public sealed class RateLimitException : DoodStreamException
{
    /// <summary>
    /// Gets the parsed <c>Retry-After</c> duration returned by the server, if present.
    /// </summary>
    public TimeSpan? RetryAfter { get; }

    /// <summary>
    /// Gets the HTTP or envelope status code associated with the rate limit error, if known.
    /// </summary>
    public int? Status { get; }

    /// <summary>
    /// Gets the server-supplied error message, if available.
    /// </summary>
    public string? ApiMessage { get; }

    /// <summary>
    /// Gets the raw <c>server_time</c> value returned by the API, if available.
    /// </summary>
    public string? ServerTime { get; }

    /// <summary>
    /// Initializes a new instance of <see cref="RateLimitException"/>.
    /// </summary>
    public RateLimitException(
        string message,
        TimeSpan? retryAfter = null,
        int? status = 429,
        string? apiMessage = null,
        string? serverTime = null,
        Exception? innerException = null)
        : base(message, innerException)
    {
        RetryAfter = retryAfter;
        Status = status;
        ApiMessage = apiMessage is null ? null : RedactPatterns(apiMessage);
        ServerTime = serverTime;
    }
}

/// <summary>
/// Exception thrown when a requested resource cannot be found (HTTP or API 404).
/// </summary>
public sealed class NotFoundException : DoodStreamException
{
    /// <summary>
    /// Gets the HTTP or envelope status code associated with the error, if known.
    /// </summary>
    public int? Status { get; }

    /// <summary>
    /// Gets the server-supplied error message, if available.
    /// </summary>
    public string? ApiMessage { get; }

    /// <summary>
    /// Gets the raw <c>server_time</c> value returned by the API, if available.
    /// </summary>
    public string? ServerTime { get; }

    /// <summary>
    /// Initializes a new instance of <see cref="NotFoundException"/>.
    /// </summary>
    public NotFoundException(
        string message,
        int? status = 404,
        string? apiMessage = null,
        string? serverTime = null,
        Exception? innerException = null)
        : base(message, innerException)
    {
        Status = status;
        ApiMessage = apiMessage is null ? null : RedactPatterns(apiMessage);
        ServerTime = serverTime;
    }
}

/// <summary>
/// Exception thrown when the API or upload CDN returns an unexpected non-200 status or non-JSON payload.
/// </summary>
public sealed class ApiException : DoodStreamException
{
    /// <summary>
    /// Gets the HTTP or API envelope status code.
    /// </summary>
    public int Status { get; }

    /// <summary>
    /// Gets the redacted message returned by the API or synthesized from the non-JSON response.
    /// </summary>
    public string ApiMessage { get; }

    /// <summary>
    /// Gets the raw <c>server_time</c> value returned by the API, if available.
    /// </summary>
    public string? ServerTime { get; }

    /// <summary>
    /// Gets a truncated, redacted snippet of the response body when parsing failed.
    /// </summary>
    public string? RawBodySnippet { get; }

    /// <summary>
    /// Initializes a new instance of <see cref="ApiException"/>.
    /// </summary>
    public ApiException(
        int status,
        string apiMessage,
        string? serverTime = null,
        string? rawBodySnippet = null,
        Exception? innerException = null)
        : base(apiMessage, innerException)
    {
        Status = status;
        ApiMessage = RedactPatterns(apiMessage);
        ServerTime = serverTime;
        RawBodySnippet = rawBodySnippet is null ? null : RedactPatterns(rawBodySnippet);
    }
}

/// <summary>
/// Exception thrown when a transport failure, DNS/TLS error, or request timeout occurs.
/// </summary>
public sealed class NetworkException : DoodStreamException
{
    /// <summary>
    /// Initializes a new instance of <see cref="NetworkException"/>.
    /// </summary>
    public NetworkException(string message, Exception? innerException = null)
        : base(message, innerException)
    {
    }
}
