using DoodStream.Sdk.Application;
using DoodStream.Sdk.Domain;
using DoodStream.Sdk.Infrastructure;

namespace DoodStream.Sdk;

/// <summary>
/// Composition root and entry point for the DoodStream .NET 10 SDK.
/// </summary>
public sealed class DoodStreamClient : IDisposable
{
    private readonly IDisposable? _ownedTransport;

    /// <summary>
    /// Gets the account information, statistics, and DMCA service.
    /// </summary>
    public AccountService Account { get; }

    /// <summary>
    /// Gets the local streaming upload, upload server, and file clone service.
    /// </summary>
    public UploadService Upload { get; }

    /// <summary>
    /// Gets the remote URL upload and queue management service.
    /// </summary>
    public RemoteUploadService RemoteUpload { get; }

    /// <summary>
    /// Gets the folder management service.
    /// </summary>
    public FolderService Folders { get; }

    /// <summary>
    /// Gets the file listing, metadata, mutation, and search service.
    /// </summary>
    public FileService Files { get; }

    /// <summary>
    /// Gets the pure, zero-network embed extras URL builder service.
    /// </summary>
    public ExtrasService Extras { get; }

    /// <summary>
    /// Initializes a new <see cref="DoodStreamClient"/> with the specified API key and default settings.
    /// </summary>
    public DoodStreamClient(string apiKey)
        : this(new DoodStreamConfig(apiKey))
    {
    }

    /// <summary>
    /// Initializes a new <see cref="DoodStreamClient"/> using the provided configuration and optional handler/clock.
    /// </summary>
    /// <param name="config">SDK configuration options.</param>
    /// <param name="httpMessageHandler">Optional custom <see cref="HttpMessageHandler"/> (not disposed by the client).</param>
    /// <param name="clock">Optional clock abstraction for deterministic retry delays.</param>
    public DoodStreamClient(
        DoodStreamConfig config,
        HttpMessageHandler? httpMessageHandler = null,
        IClock? clock = null)
        : this(
            config,
            httpMessageHandler is null
                ? new HttpClient { Timeout = Timeout.InfiniteTimeSpan }
                : new HttpClient(httpMessageHandler, disposeHandler: false) { Timeout = Timeout.InfiniteTimeSpan },
            ownsHttpClient: true,
            clock)
    {
    }

    /// <summary>
    /// Initializes a new <see cref="DoodStreamClient"/> using a caller-managed <see cref="HttpClient"/>.
    /// </summary>
    /// <param name="config">SDK configuration options.</param>
    /// <param name="httpClient">Caller-managed <see cref="HttpClient"/> (not disposed by the client).</param>
    /// <param name="clock">Optional clock abstraction for deterministic retry delays.</param>
    public DoodStreamClient(
        DoodStreamConfig config,
        HttpClient httpClient,
        IClock? clock = null)
        : this(config, httpClient, ownsHttpClient: false, clock)
    {
    }

    internal DoodStreamClient(
        DoodStreamConfig config,
        HttpClient httpClient,
        bool ownsHttpClient,
        IClock? clock = null)
    {
        if (config is null)
        {
            throw new ValidationException("config cannot be null.");
        }

        if (httpClient is null)
        {
            throw new ValidationException("httpClient cannot be null.");
        }

        config.Validate();

        var effectiveClock = clock ?? SystemClock.Instance;
        var httpTransport = new HttpDoodStreamTransport(httpClient, config, effectiveClock, ownsHttpClient);
        var retryingTransport = new RetryingHttpTransport(httpTransport, config.RetryPolicy, effectiveClock);
        _ownedTransport = retryingTransport;

        Account = new AccountService(retryingTransport, config.ApiKey);
        Upload = new UploadService(retryingTransport, config.ApiKey);
        RemoteUpload = new RemoteUploadService(retryingTransport, config.ApiKey);
        Folders = new FolderService(retryingTransport, config.ApiKey);
        Files = new FileService(retryingTransport, config.ApiKey);
        Extras = new ExtrasService(config.GetNormalizedEmbedBaseUrl());
    }

    /// <summary>
    /// Disposes the underlying owned <see cref="HttpClient"/>, if created by this instance.
    /// </summary>
    public void Dispose()
    {
        _ownedTransport?.Dispose();
    }
}
