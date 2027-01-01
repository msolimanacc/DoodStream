using System.Globalization;
using DoodStream.Sdk.Domain;
using DoodStream.Sdk.Infrastructure;

namespace DoodStream.Sdk.Application;

/// <summary>
/// Service for listing, inspecting, renaming, moving, and searching DoodStream video files.
/// </summary>
public sealed class FileService
{
    private readonly IHttpTransport _transport;
    private readonly string _apiKey;

    internal FileService(IHttpTransport transport, string apiKey)
    {
        _transport = transport;
        _apiKey = apiKey;
    }

    /// <summary>
    /// Lists video files with optional pagination, folder, and created-time filters via <c>GET /file/list</c>.
    /// </summary>
    public async Task<FileListPage> ListAsync(
        int? page = null,
        int? perPage = null,
        string? folderId = null,
        CreatedFilter? created = null,
        CancellationToken cancellationToken = default)
    {
        var query = new Dictionary<string, string>(StringComparer.Ordinal);
        if (page.HasValue)
        {
            if (page.Value <= 0)
            {
                throw new ValidationException("page must be greater than zero.");
            }

            query["page"] = page.Value.ToString(CultureInfo.InvariantCulture);
        }

        if (perPage.HasValue)
        {
            if (perPage.Value is < 1 or > 200)
            {
                throw new ValidationException("perPage must be between 1 and 200.");
            }

            query["per_page"] = perPage.Value.ToString(CultureInfo.InvariantCulture);
        }

        if (folderId is not null)
        {
            if (string.IsNullOrWhiteSpace(folderId))
            {
                throw new ValidationException("folderId cannot be empty or whitespace when provided.");
            }

            query["fld_id"] = folderId;
        }

        if (created.HasValue)
        {
            query["created"] = ValidateAndFormatCreated(created.Value);
        }

        var response = await _transport.GetAsync(
            "/file/list",
            query.Count > 0 ? query : null,
            isIdempotent: true,
            cancellationToken).ConfigureAwait(false);
        return DoodStreamJson.ParseFileListPage(response, _apiKey);
    }

    /// <summary>
    /// Checks status for a single file via <c>GET /file/check</c>.
    /// </summary>
    public Task<IReadOnlyList<FileStatusItem>> CheckStatusAsync(
        string fileCode,
        CancellationToken cancellationToken = default) =>
        CheckStatusAsync([fileCode], cancellationToken);

    /// <summary>
    /// Checks status for one or more files via <c>GET /file/check</c>.
    /// </summary>
    public async Task<IReadOnlyList<FileStatusItem>> CheckStatusAsync(
        IEnumerable<string> fileCodes,
        CancellationToken cancellationToken = default)
    {
        var query = new Dictionary<string, string>(StringComparer.Ordinal)
        {
            ["file_code"] = JoinAndValidateFileCodes(fileCodes)
        };
        var response = await _transport.GetAsync("/file/check", query, isIdempotent: true, cancellationToken)
            .ConfigureAwait(false);
        return DoodStreamJson.ParseFileStatusList(response, _apiKey);
    }

    /// <summary>
    /// Retrieves detailed metadata for a single file via <c>GET /file/info</c>.
    /// </summary>
    public Task<IReadOnlyList<FileInfoItem>> GetInfoAsync(
        string fileCode,
        CancellationToken cancellationToken = default) =>
        GetInfoAsync([fileCode], cancellationToken);

    /// <summary>
    /// Retrieves detailed metadata for one or more files via <c>GET /file/info</c>.
    /// </summary>
    public async Task<IReadOnlyList<FileInfoItem>> GetInfoAsync(
        IEnumerable<string> fileCodes,
        CancellationToken cancellationToken = default)
    {
        var query = new Dictionary<string, string>(StringComparer.Ordinal)
        {
            ["file_code"] = JoinAndValidateFileCodes(fileCodes)
        };
        var response = await _transport.GetAsync("/file/info", query, isIdempotent: true, cancellationToken)
            .ConfigureAwait(false);
        return DoodStreamJson.ParseFileInfoList(response, _apiKey);
    }

    /// <summary>
    /// Retrieves image URLs for a single file via <c>GET /file/image</c>.
    /// </summary>
    public Task<IReadOnlyList<FileImageItem>> GetImagesAsync(
        string fileCode,
        CancellationToken cancellationToken = default) =>
        GetImagesAsync([fileCode], cancellationToken);

    /// <summary>
    /// Retrieves image URLs for one or more files via <c>GET /file/image</c>.
    /// </summary>
    public async Task<IReadOnlyList<FileImageItem>> GetImagesAsync(
        IEnumerable<string> fileCodes,
        CancellationToken cancellationToken = default)
    {
        var query = new Dictionary<string, string>(StringComparer.Ordinal)
        {
            ["file_code"] = JoinAndValidateFileCodes(fileCodes)
        };
        var response = await _transport.GetAsync("/file/image", query, isIdempotent: true, cancellationToken)
            .ConfigureAwait(false);
        return DoodStreamJson.ParseFileImageList(response, _apiKey);
    }

    /// <summary>
    /// Renames a video file via <c>GET /file/rename</c>.
    /// </summary>
    public async Task<bool> RenameAsync(
        string fileCode,
        string title,
        CancellationToken cancellationToken = default)
    {
        if (string.IsNullOrWhiteSpace(fileCode))
        {
            throw new ValidationException("fileCode is required and cannot be empty or whitespace.");
        }

        if (string.IsNullOrWhiteSpace(title))
        {
            throw new ValidationException("title is required and cannot be empty or whitespace.");
        }

        var query = new Dictionary<string, string>(StringComparer.Ordinal)
        {
            ["file_code"] = fileCode,
            ["title"] = title
        };
        var response = await _transport.GetAsync("/file/rename", query, isIdempotent: false, cancellationToken)
            .ConfigureAwait(false);
        return DoodStreamJson.ParseBooleanResult(response, _apiKey);
    }

    /// <summary>
    /// Moves a video file into another folder via <c>GET /file/move</c>. Use <c>"0"</c> for the root folder.
    /// </summary>
    public async Task<bool> MoveAsync(
        string fileCode,
        string folderId,
        CancellationToken cancellationToken = default)
    {
        if (string.IsNullOrWhiteSpace(fileCode))
        {
            throw new ValidationException("fileCode is required and cannot be empty or whitespace.");
        }

        if (string.IsNullOrWhiteSpace(folderId))
        {
            throw new ValidationException("folderId is required and cannot be empty or whitespace.");
        }

        var query = new Dictionary<string, string>(StringComparer.Ordinal)
        {
            ["file_code"] = fileCode,
            ["fld_id"] = folderId
        };
        var response = await _transport.GetAsync("/file/move", query, isIdempotent: false, cancellationToken)
            .ConfigureAwait(false);
        return DoodStreamJson.ParseBooleanResult(response, _apiKey);
    }

    /// <summary>
    /// Searches videos via <c>GET /search/videos</c>.
    /// </summary>
    public async Task<IReadOnlyList<FileListItem>> SearchAsync(
        string searchTerm,
        CancellationToken cancellationToken = default)
    {
        if (string.IsNullOrWhiteSpace(searchTerm))
        {
            throw new ValidationException("searchTerm is required and cannot be empty or whitespace.");
        }

        var query = new Dictionary<string, string>(StringComparer.Ordinal)
        {
            ["search_term"] = searchTerm
        };
        var response = await _transport.GetAsync("/search/videos", query, isIdempotent: true, cancellationToken)
            .ConfigureAwait(false);
        return DoodStreamJson.ParseSearchVideos(response, _apiKey);
    }

    private static string ValidateAndFormatCreated(CreatedFilter created)
    {
        if (created.MinutesAgo.HasValue)
        {
            if (created.MinutesAgo.Value < 0)
            {
                throw new ValidationException("created minutes ago must be non-negative.");
            }

            return created.MinutesAgo.Value.ToString(CultureInfo.InvariantCulture);
        }

        if (created.Timestamp is not null)
        {
            if (string.IsNullOrWhiteSpace(created.Timestamp))
            {
                throw new ValidationException("created timestamp cannot be empty or whitespace.");
            }

            return created.Timestamp;
        }

        throw new ValidationException("created filter cannot be empty.");
    }

    private static string JoinAndValidateFileCodes(IEnumerable<string>? fileCodes)
    {
        if (fileCodes is null)
        {
            throw new ValidationException("fileCodes cannot be null.");
        }

        var validated = new List<string>();
        foreach (var code in fileCodes)
        {
            if (string.IsNullOrWhiteSpace(code))
            {
                throw new ValidationException("Each fileCode must be non-empty and non-whitespace.");
            }

            validated.Add(code);
        }

        if (validated.Count == 0)
        {
            throw new ValidationException("At least one fileCode is required.");
        }

        return string.Join(',', validated);
    }
}
