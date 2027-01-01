namespace DoodStream.Sdk.Domain;

/// <summary>
/// Configuration options for <see cref="DoodStreamClient"/>.
/// </summary>
public sealed class DoodStreamConfig
{
    /// <summary>
    /// The default DoodStream API base URL.
    /// </summary>
    public const string DefaultBaseUrl = "https://doodapi.co/api";

    /// <summary>
    /// The default DoodStream embed base URL used by <see cref="Application.ExtrasService"/>.
    /// </summary>
    public const string DefaultEmbedBaseUrl = "https://dood.so";

    /// <summary>
    /// The default timeout for standard API requests (30 seconds).
    /// </summary>
    public static readonly TimeSpan DefaultTimeout = TimeSpan.FromSeconds(30);

    /// <summary>
    /// The default timeout for multipart video upload requests (10 minutes).
    /// </summary>
    public static readonly TimeSpan DefaultUploadTimeout = TimeSpan.FromMinutes(10);

    /// <summary>
    /// Initializes a new instance of <see cref="DoodStreamConfig"/> for dependency injection binding.
    /// </summary>
    public DoodStreamConfig()
    {
    }

    /// <summary>
    /// Initializes a new instance of <see cref="DoodStreamConfig"/> with the specified API key.
    /// </summary>
    /// <param name="apiKey">The DoodStream API key.</param>
    public DoodStreamConfig(string apiKey)
    {
        ApiKey = apiKey;
    }

    /// <summary>
    /// Gets or sets the DoodStream API key.
    /// </summary>
    public string ApiKey { get; set; } = string.Empty;

    /// <summary>
    /// Gets or sets the API base URL. Trailing slashes are ignored when building requests.
    /// </summary>
    public string BaseUrl { get; set; } = DefaultBaseUrl;

    /// <summary>
    /// Gets or sets the embed base URL used for zero-network extras builders. Trailing slashes are ignored.
    /// </summary>
    public string EmbedBaseUrl { get; set; } = DefaultEmbedBaseUrl;

    /// <summary>
    /// Gets or sets the timeout for standard API GET requests.
    /// </summary>
    public TimeSpan Timeout { get; set; } = DefaultTimeout;

    /// <summary>
    /// Gets or sets the timeout for multipart video upload POST requests.
    /// </summary>
    public TimeSpan UploadTimeout { get; set; } = DefaultUploadTimeout;

    /// <summary>
    /// Gets or sets the retry policy applied by the HTTP transport.
    /// </summary>
    public RetryPolicy RetryPolicy { get; set; } = RetryPolicy.Default;

    /// <summary>
    /// Gets or sets an optional <c>User-Agent</c> header sent with every request.
    /// </summary>
    public string? UserAgent { get; set; }

    /// <summary>
    /// Gets or sets an optional client-side rate-limiter hook invoked before each HTTP wire attempt.
    /// Disabled (<see langword="null"/>) by default to avoid global state in short-lived environments.
    /// </summary>
    public Func<CancellationToken, Task>? RateLimiter { get; set; }

    /// <summary>
    /// Validates this configuration and throws <see cref="ValidationException"/> if invalid.
    /// </summary>
    public void Validate()
    {
        if (string.IsNullOrWhiteSpace(ApiKey))
        {
            throw new ValidationException("ApiKey is required and cannot be empty or whitespace.");
        }

        ValidateHttpUrl(BaseUrl, nameof(BaseUrl));
        ValidateHttpUrl(EmbedBaseUrl, nameof(EmbedBaseUrl));

        if (Timeout <= TimeSpan.Zero)
        {
            throw new ValidationException("Timeout must be greater than zero.");
        }

        if (UploadTimeout <= TimeSpan.Zero)
        {
            throw new ValidationException("UploadTimeout must be greater than zero.");
        }

        if (RetryPolicy is null)
        {
            throw new ValidationException("RetryPolicy cannot be null.");
        }

        RetryPolicy.Validate();
    }

    internal string GetNormalizedBaseUrl() => BaseUrl.Trim().TrimEnd('/');

    internal string GetNormalizedEmbedBaseUrl() => EmbedBaseUrl.Trim().TrimEnd('/');

    /// <summary>
    /// Returns a redacted string representation that never exposes <see cref="ApiKey"/>.
    /// </summary>
    public override string ToString()
    {
        var maskedKey = string.IsNullOrEmpty(ApiKey) ? string.Empty : DoodStreamException.RedactedMarker;
        return $"DoodStreamConfig {{ ApiKey = {maskedKey}, BaseUrl = {BaseUrl}, EmbedBaseUrl = {EmbedBaseUrl}, Timeout = {Timeout}, UploadTimeout = {UploadTimeout}, RetryPolicy = {RetryPolicy}, UserAgent = {UserAgent ?? "<null>"} }}";
    }

    private static void ValidateHttpUrl(string? value, string name)
    {
        if (string.IsNullOrWhiteSpace(value) ||
            !Uri.TryCreate(value.Trim(), UriKind.Absolute, out var uri) ||
            (uri.Scheme != Uri.UriSchemeHttp && uri.Scheme != Uri.UriSchemeHttps))
        {
            throw new ValidationException($"{name} must be a valid absolute HTTP or HTTPS URL.");
        }
    }
}
