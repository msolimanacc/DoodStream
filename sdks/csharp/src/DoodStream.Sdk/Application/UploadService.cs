using DoodStream.Sdk.Domain;
using DoodStream.Sdk.Infrastructure;

namespace DoodStream.Sdk.Application;

/// <summary>
/// Service for dynamic upload server discovery, streaming multipart uploads, and file cloning.
/// </summary>
public sealed class UploadService
{
    private readonly IHttpTransport _transport;
    private readonly string _apiKey;

    internal UploadService(IHttpTransport transport, string apiKey)
    {
        _transport = transport;
        _apiKey = apiKey;
    }

    /// <summary>
    /// Requests a dynamic upload server URL via <c>GET /upload/server</c>.
    /// </summary>
    public async Task<UploadServer> GetUploadServerAsync(CancellationToken cancellationToken = default)
    {
        var response = await _transport.GetAsync("/upload/server", null, isIdempotent: true, cancellationToken)
            .ConfigureAwait(false);
        return DoodStreamJson.ParseUploadServer(response, _apiKey);
    }

    /// <summary>
    /// Streams a file from disk to a known upload server URL. Retries on HTTP/API 429 reusing the same server URL.
    /// </summary>
    public async Task<IReadOnlyList<UploadedFile>> UploadToServerAsync(
        string uploadServerUrl,
        string filePath,
        string? folderId = null,
        CancellationToken cancellationToken = default)
    {
        ValidateHttpUrl(uploadServerUrl, nameof(uploadServerUrl));
        ValidateFilePath(filePath);
        ValidateOptionalNonWhitespace(folderId, nameof(folderId));

        var fileName = Path.GetFileName(filePath);
        var filePart = new MultipartFilePart(
            fileName,
            () => new FileStream(filePath, FileMode.Open, FileAccess.Read, FileShare.Read, bufferSize: 81920, useAsync: true),
            IsReplayable: true);

        return await SendUploadAsync(uploadServerUrl, folderId, filePart, cancellationToken).ConfigureAwait(false);
    }

    /// <summary>
    /// Streams a caller-owned <see cref="Stream"/> to a known upload server URL without buffering or retrying.
    /// </summary>
    public async Task<IReadOnlyList<UploadedFile>> UploadToServerAsync(
        string uploadServerUrl,
        Stream stream,
        string fileName,
        string? folderId = null,
        CancellationToken cancellationToken = default)
    {
        ValidateHttpUrl(uploadServerUrl, nameof(uploadServerUrl));
        ValidateStream(stream, fileName);
        ValidateOptionalNonWhitespace(folderId, nameof(folderId));

        var filePart = new MultipartFilePart(fileName, () => stream, IsReplayable: false);
        return await SendUploadAsync(uploadServerUrl, folderId, filePart, cancellationToken).ConfigureAwait(false);
    }

    /// <summary>
    /// Streams content from a replayable <paramref name="streamFactory"/> to a known upload server URL.
    /// Retries on HTTP/API 429 reusing the same server URL.
    /// </summary>
    public async Task<IReadOnlyList<UploadedFile>> UploadToServerAsync(
        string uploadServerUrl,
        Func<Stream> streamFactory,
        string fileName,
        string? folderId = null,
        CancellationToken cancellationToken = default)
    {
        ValidateHttpUrl(uploadServerUrl, nameof(uploadServerUrl));
        ValidateStreamFactory(streamFactory, fileName);
        ValidateOptionalNonWhitespace(folderId, nameof(folderId));

        var filePart = new MultipartFilePart(fileName, streamFactory, IsReplayable: true);
        return await SendUploadAsync(uploadServerUrl, folderId, filePart, cancellationToken).ConfigureAwait(false);
    }

    /// <summary>
    /// Fetches an upload server and streams a file from disk. Retries upload POST on 429 reusing the same server URL.
    /// </summary>
    public async Task<IReadOnlyList<UploadedFile>> UploadFileAsync(
        string filePath,
        string? folderId = null,
        CancellationToken cancellationToken = default)
    {
        ValidateFilePath(filePath);
        ValidateOptionalNonWhitespace(folderId, nameof(folderId));

        var server = await GetUploadServerAsync(cancellationToken).ConfigureAwait(false);
        return await UploadToServerAsync(server.Url, filePath, folderId, cancellationToken).ConfigureAwait(false);
    }

    /// <summary>
    /// Fetches an upload server and streams a caller-owned <see cref="Stream"/> without buffering or retrying the POST.
    /// </summary>
    public async Task<IReadOnlyList<UploadedFile>> UploadFileAsync(
        Stream stream,
        string fileName,
        string? folderId = null,
        CancellationToken cancellationToken = default)
    {
        ValidateStream(stream, fileName);
        ValidateOptionalNonWhitespace(folderId, nameof(folderId));

        var server = await GetUploadServerAsync(cancellationToken).ConfigureAwait(false);
        return await UploadToServerAsync(server.Url, stream, fileName, folderId, cancellationToken).ConfigureAwait(false);
    }

    /// <summary>
    /// Fetches an upload server and streams content from a replayable <paramref name="streamFactory"/>.
    /// Retries upload POST on 429 reusing the same server URL.
    /// </summary>
    public async Task<IReadOnlyList<UploadedFile>> UploadFileAsync(
        Func<Stream> streamFactory,
        string fileName,
        string? folderId = null,
        CancellationToken cancellationToken = default)
    {
        ValidateStreamFactory(streamFactory, fileName);
        ValidateOptionalNonWhitespace(folderId, nameof(folderId));

        var server = await GetUploadServerAsync(cancellationToken).ConfigureAwait(false);
        return await UploadToServerAsync(server.Url, streamFactory, fileName, folderId, cancellationToken).ConfigureAwait(false);
    }

    /// <summary>
    /// Clones an existing video file via <c>GET /file/clone</c>.
    /// </summary>
    public async Task<ClonedFile> CloneFileAsync(
        string fileCode,
        string? folderId = null,
        CancellationToken cancellationToken = default)
    {
        if (string.IsNullOrWhiteSpace(fileCode))
        {
            throw new ValidationException("fileCode is required and cannot be empty or whitespace.");
        }

        ValidateOptionalNonWhitespace(folderId, nameof(folderId));

        var query = new Dictionary<string, string>(StringComparer.Ordinal)
        {
            ["file_code"] = fileCode
        };
        if (folderId is not null)
        {
            query["fld_id"] = folderId;
        }

        var response = await _transport.GetAsync("/file/clone", query, isIdempotent: false, cancellationToken)
            .ConfigureAwait(false);
        return DoodStreamJson.ParseClonedFile(response, _apiKey);
    }

    private async Task<IReadOnlyList<UploadedFile>> SendUploadAsync(
        string uploadServerUrl,
        string? folderId,
        MultipartFilePart filePart,
        CancellationToken cancellationToken)
    {
        var fields = new Dictionary<string, string>(StringComparer.Ordinal);
        if (folderId is not null)
        {
            fields["fld_id"] = folderId;
        }

        var response = await _transport.PostMultipartAsync(uploadServerUrl, fields, filePart, cancellationToken)
            .ConfigureAwait(false);
        return DoodStreamJson.ParseUploadedFiles(response, _apiKey);
    }

    private static void ValidateFilePath(string filePath)
    {
        if (string.IsNullOrWhiteSpace(filePath))
        {
            throw new ValidationException("filePath is required and cannot be empty or whitespace.");
        }

        if (!File.Exists(filePath))
        {
            throw new FileNotFoundException($"Upload file does not exist: '{filePath}'.", filePath);
        }
    }

    private static void ValidateStream(Stream? stream, string fileName)
    {
        if (stream is null)
        {
            throw new ValidationException("stream cannot be null.");
        }

        if (!stream.CanRead)
        {
            throw new ValidationException("stream must be readable.");
        }

        if (string.IsNullOrWhiteSpace(fileName))
        {
            throw new ValidationException("fileName is required and cannot be empty or whitespace.");
        }
    }

    private static void ValidateStreamFactory(Func<Stream>? streamFactory, string fileName)
    {
        if (streamFactory is null)
        {
            throw new ValidationException("streamFactory cannot be null.");
        }

        if (string.IsNullOrWhiteSpace(fileName))
        {
            throw new ValidationException("fileName is required and cannot be empty or whitespace.");
        }
    }

    private static void ValidateHttpUrl(string? url, string paramName)
    {
        if (string.IsNullOrWhiteSpace(url) ||
            !Uri.TryCreate(url, UriKind.Absolute, out var uri) ||
            (uri.Scheme != Uri.UriSchemeHttp && uri.Scheme != Uri.UriSchemeHttps))
        {
            throw new ValidationException($"{paramName} must be a valid absolute HTTP or HTTPS URL.");
        }
    }

    private static void ValidateOptionalNonWhitespace(string? value, string paramName)
    {
        if (value is not null && string.IsNullOrWhiteSpace(value))
        {
            throw new ValidationException($"{paramName} cannot be empty or whitespace when provided.");
        }
    }
}
