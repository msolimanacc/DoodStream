using DoodStream.Sdk.Domain;
using DoodStream.Sdk.Infrastructure;

namespace DoodStream.Sdk.Application;

/// <summary>
/// Service for managing DoodStream remote URL uploads and queue actions.
/// </summary>
public sealed class RemoteUploadService
{
    private readonly IHttpTransport _transport;
    private readonly string _apiKey;

    internal RemoteUploadService(IHttpTransport transport, string apiKey)
    {
        _transport = transport;
        _apiKey = apiKey;
    }

    /// <summary>
    /// Queues a remote URL upload via <c>GET /upload/url</c>.
    /// </summary>
    public async Task<RemoteUploadAdded> AddAsync(
        string url,
        string? folderId = null,
        string? newTitle = null,
        CancellationToken cancellationToken = default)
    {
        if (string.IsNullOrWhiteSpace(url) ||
            !Uri.TryCreate(url, UriKind.Absolute, out var uri) ||
            (uri.Scheme != Uri.UriSchemeHttp && uri.Scheme != Uri.UriSchemeHttps))
        {
            throw new ValidationException("url must be a valid absolute HTTP or HTTPS URL.");
        }

        if (folderId is not null && string.IsNullOrWhiteSpace(folderId))
        {
            throw new ValidationException("folderId cannot be empty or whitespace when provided.");
        }

        if (newTitle is not null && string.IsNullOrWhiteSpace(newTitle))
        {
            throw new ValidationException("newTitle cannot be empty or whitespace when provided.");
        }

        var query = new Dictionary<string, string>(StringComparer.Ordinal)
        {
            ["url"] = url
        };
        if (folderId is not null)
        {
            query["fld_id"] = folderId;
        }

        if (newTitle is not null)
        {
            query["new_title"] = newTitle;
        }

        var response = await _transport.GetAsync("/upload/url", query, isIdempotent: false, cancellationToken)
            .ConfigureAwait(false);
        return DoodStreamJson.ParseRemoteUploadAdded(response, _apiKey);
    }

    /// <summary>
    /// Lists all active and recent remote uploads via <c>GET /urlupload/list</c>.
    /// </summary>
    public async Task<IReadOnlyList<RemoteUploadItem>> ListAsync(CancellationToken cancellationToken = default)
    {
        var response = await _transport.GetAsync("/urlupload/list", null, isIdempotent: true, cancellationToken)
            .ConfigureAwait(false);
        return DoodStreamJson.ParseRemoteUploadList(response, _apiKey);
    }

    /// <summary>
    /// Retrieves status for a specific remote upload transfer via <c>GET /urlupload/status</c>.
    /// </summary>
    public async Task<IReadOnlyList<RemoteUploadItem>> GetStatusAsync(
        string fileCode,
        CancellationToken cancellationToken = default)
    {
        if (string.IsNullOrWhiteSpace(fileCode))
        {
            throw new ValidationException("fileCode is required and cannot be empty or whitespace.");
        }

        var query = new Dictionary<string, string>(StringComparer.Ordinal)
        {
            ["file_code"] = fileCode
        };
        var response = await _transport.GetAsync("/urlupload/status", query, isIdempotent: true, cancellationToken)
            .ConfigureAwait(false);
        return DoodStreamJson.ParseRemoteUploadList(response, _apiKey);
    }

    /// <summary>
    /// Retrieves remote upload slot counts via <c>GET /urlupload/slots</c>.
    /// </summary>
    public async Task<RemoteUploadSlots> GetSlotsAsync(CancellationToken cancellationToken = default)
    {
        var response = await _transport.GetAsync("/urlupload/slots", null, isIdempotent: true, cancellationToken)
            .ConfigureAwait(false);
        return DoodStreamJson.ParseRemoteUploadSlots(response, _apiKey);
    }

    /// <summary>
    /// Performs remote upload queue actions via <c>GET /urlupload/actions</c>.
    /// </summary>
    public async Task<RemoteUploadActionResult> PerformActionsAsync(
        RemoteUploadActionsOptions options,
        CancellationToken cancellationToken = default)
    {
        if (options is null)
        {
            throw new ValidationException("options cannot be null.");
        }

        if (options.DeleteCode is not null && string.IsNullOrWhiteSpace(options.DeleteCode))
        {
            throw new ValidationException("DeleteCode cannot be empty or whitespace when provided.");
        }

        var hasAction = options.RestartErrors.HasValue ||
                        options.ClearErrors.HasValue ||
                        options.ClearAll.HasValue ||
                        options.DeleteCode is not null;

        if (!hasAction)
        {
            throw new ValidationException("At least one remote upload action option must be specified.");
        }

        var query = new Dictionary<string, string>(StringComparer.Ordinal);
        if (options.RestartErrors.HasValue)
        {
            query["restart_errors"] = options.RestartErrors.Value ? "1" : "0";
        }

        if (options.ClearErrors.HasValue)
        {
            query["clear_errors"] = options.ClearErrors.Value ? "1" : "0";
        }

        if (options.ClearAll.HasValue)
        {
            query["clear_all"] = options.ClearAll.Value ? "1" : "0";
        }

        if (options.DeleteCode is not null)
        {
            query["delete_code"] = options.DeleteCode;
        }

        var response = await _transport.GetAsync("/urlupload/actions", query, isIdempotent: false, cancellationToken)
            .ConfigureAwait(false);
        return DoodStreamJson.ParseRemoteUploadActionResult(response, _apiKey);
    }

    /// <summary>
    /// Restarts all failed remote uploads.
    /// </summary>
    public Task<RemoteUploadActionResult> RestartErrorsAsync(CancellationToken cancellationToken = default) =>
        PerformActionsAsync(new RemoteUploadActionsOptions(RestartErrors: true), cancellationToken);

    /// <summary>
    /// Clears all failed remote uploads.
    /// </summary>
    public Task<RemoteUploadActionResult> ClearErrorsAsync(CancellationToken cancellationToken = default) =>
        PerformActionsAsync(new RemoteUploadActionsOptions(ClearErrors: true), cancellationToken);

    /// <summary>
    /// Clears all remote uploads from the queue.
    /// </summary>
    public Task<RemoteUploadActionResult> ClearAllAsync(CancellationToken cancellationToken = default) =>
        PerformActionsAsync(new RemoteUploadActionsOptions(ClearAll: true), cancellationToken);

    /// <summary>
    /// Deletes a specific remote upload transfer by file code.
    /// </summary>
    public Task<RemoteUploadActionResult> DeleteTransferAsync(
        string fileCode,
        CancellationToken cancellationToken = default)
    {
        if (string.IsNullOrWhiteSpace(fileCode))
        {
            throw new ValidationException("fileCode is required and cannot be empty or whitespace.");
        }

        return PerformActionsAsync(new RemoteUploadActionsOptions(DeleteCode: fileCode), cancellationToken);
    }
}
