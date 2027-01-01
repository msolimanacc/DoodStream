using DoodStream.Sdk.Domain;
using DoodStream.Sdk.Infrastructure;

namespace DoodStream.Sdk.Application;

/// <summary>
/// Service for creating, renaming, and listing DoodStream folders.
/// </summary>
public sealed class FolderService
{
    private readonly IHttpTransport _transport;
    private readonly string _apiKey;

    internal FolderService(IHttpTransport transport, string apiKey)
    {
        _transport = transport;
        _apiKey = apiKey;
    }

    /// <summary>
    /// Creates a new folder via <c>GET /folder/create</c>.
    /// </summary>
    public async Task<CreatedFolder> CreateAsync(
        string name,
        string? parentId = null,
        CancellationToken cancellationToken = default)
    {
        if (string.IsNullOrWhiteSpace(name))
        {
            throw new ValidationException("name is required and cannot be empty or whitespace.");
        }

        if (parentId is not null && string.IsNullOrWhiteSpace(parentId))
        {
            throw new ValidationException("parentId cannot be empty or whitespace when provided.");
        }

        var query = new Dictionary<string, string>(StringComparer.Ordinal)
        {
            ["name"] = name
        };
        if (parentId is not null)
        {
            query["parent_id"] = parentId;
        }

        var response = await _transport.GetAsync("/folder/create", query, isIdempotent: false, cancellationToken)
            .ConfigureAwait(false);
        return DoodStreamJson.ParseCreatedFolder(response, _apiKey);
    }

    /// <summary>
    /// Renames an existing folder via <c>GET /folder/rename</c>.
    /// </summary>
    public async Task<bool> RenameAsync(
        string folderId,
        string name,
        CancellationToken cancellationToken = default)
    {
        if (string.IsNullOrWhiteSpace(folderId))
        {
            throw new ValidationException("folderId is required and cannot be empty or whitespace.");
        }

        if (string.IsNullOrWhiteSpace(name))
        {
            throw new ValidationException("name is required and cannot be empty or whitespace.");
        }

        var query = new Dictionary<string, string>(StringComparer.Ordinal)
        {
            ["fld_id"] = folderId,
            ["name"] = name
        };
        var response = await _transport.GetAsync("/folder/rename", query, isIdempotent: false, cancellationToken)
            .ConfigureAwait(false);
        return DoodStreamJson.ParseBooleanResult(response, _apiKey);
    }

    /// <summary>
    /// Lists child folders and optionally files via <c>GET /folder/list</c>.
    /// </summary>
    public async Task<FolderContents> ListAsync(
        string folderId = "0",
        bool? onlyFolders = null,
        CancellationToken cancellationToken = default)
    {
        if (string.IsNullOrWhiteSpace(folderId))
        {
            throw new ValidationException("folderId is required and cannot be empty or whitespace.");
        }

        var query = new Dictionary<string, string>(StringComparer.Ordinal)
        {
            ["fld_id"] = folderId
        };
        if (onlyFolders.HasValue)
        {
            query["only_folders"] = onlyFolders.Value ? "1" : "0";
        }

        var response = await _transport.GetAsync("/folder/list", query, isIdempotent: true, cancellationToken)
            .ConfigureAwait(false);
        return DoodStreamJson.ParseFolderContents(response, _apiKey);
    }
}
