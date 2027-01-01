namespace DoodStream.Sdk.Domain;

/// <summary>
/// Raw HTTP response returned by an <see cref="IHttpTransport"/> implementation.
/// </summary>
public sealed record DoodStreamHttpResponse(
    int StatusCode,
    string Body,
    TimeSpan? RetryAfter = null);

/// <summary>
/// Represents the streaming file part of a multipart upload request.
/// </summary>
/// <param name="FileName">The file name transmitted in the <c>Content-Disposition</c> header.</param>
/// <param name="OpenStream">Factory invoked to obtain the stream for an upload attempt.</param>
/// <param name="IsReplayable">
/// <see langword="true"/> when <paramref name="OpenStream"/> produces a fresh stream on each retry attempt;
/// <see langword="false"/> for caller-supplied single-use streams.
/// </param>
/// <param name="ContentType">Optional media type for the file part.</param>
public sealed record MultipartFilePart(
    string FileName,
    Func<Stream> OpenStream,
    bool IsReplayable,
    string? ContentType = null);

/// <summary>
/// Port interface defining HTTP operations required by application services.
/// </summary>
public interface IHttpTransport
{
    /// <summary>
    /// Executes an authenticated GET request against the configured DoodStream API base URL.
    /// </summary>
    Task<DoodStreamHttpResponse> GetAsync(
        string path,
        IReadOnlyDictionary<string, string>? query,
        bool isIdempotent,
        CancellationToken cancellationToken = default);

    /// <summary>
    /// Executes a streaming multipart POST request against a dynamic upload server URL.
    /// </summary>
    Task<DoodStreamHttpResponse> PostMultipartAsync(
        string absoluteUrl,
        IReadOnlyDictionary<string, string> fields,
        MultipartFilePart filePart,
        CancellationToken cancellationToken = default);
}
