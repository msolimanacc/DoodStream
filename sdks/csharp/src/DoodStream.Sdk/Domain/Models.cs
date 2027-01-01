namespace DoodStream.Sdk.Domain;

internal sealed record ResponseMetadata(int Status, string Msg, string? ServerTime);

/// <summary>
/// Normalized representation of <c>storage_left</c> bytes or <c>"unlimited"</c>.
/// </summary>
public readonly record struct StorageLeft(long? Bytes, bool IsUnlimited);

/// <summary>
/// Normalized response model for <c>GET /account/info</c>.
/// </summary>
public sealed record AccountInfo(
    string Email,
    string Balance,
    long StorageUsed,
    long? StorageLeft,
    bool IsStorageUnlimited,
    string? PremiumExpire);

/// <summary>
/// Normalized daily account report item for <c>GET /account/stats</c>.
/// </summary>
public sealed record AccountStat(
    string ProfitViews,
    long Downloads,
    long Views,
    string Day,
    string ProfitTotal);

/// <summary>
/// Normalized DMCA item for <c>GET /dmca/list</c>.
/// </summary>
public sealed record DmcaItem(
    string ReportedOn,
    string ProtectedDownload,
    string ProtectedEmbed,
    string FileCode,
    string FolderId,
    string DisabledOn);

/// <summary>
/// Normalized upload server result for <c>GET /upload/server</c>.
/// </summary>
public sealed record UploadServer(string Url);

/// <summary>
/// Normalized uploaded video entry returned by <c>POST {uploadServerUrl}</c>.
/// </summary>
public sealed record UploadedFile(
    string DownloadUrl,
    string SingleImg,
    int Status,
    string FileCode,
    string SplashImg,
    bool CanPlay,
    long Size,
    long Length,
    string Uploaded,
    string ProtectedEmbed,
    string ProtectedDownload,
    string Title);

/// <summary>
/// Normalized response model for <c>GET /file/clone</c>.
/// </summary>
public sealed record ClonedFile(
    string EmbedUrl,
    string DownloadUrl,
    string ProtectedDownload,
    string ProtectedEmbed,
    string FileCode);

/// <summary>
/// Normalized response model for <c>GET /upload/url</c>.
/// </summary>
public sealed record RemoteUploadAdded(
    string FileCode,
    string NewTitle,
    long TotalSlots,
    long UsedSlots);

/// <summary>
/// Normalized remote upload transfer item for <c>GET /urlupload/list</c> and <c>GET /urlupload/status</c>.
/// </summary>
public sealed record RemoteUploadItem(
    long BytesTotal,
    string Created,
    string RemoteUrl,
    string Status,
    string FileCode,
    long BytesDownloaded,
    string FolderId);

/// <summary>
/// Normalized slot usage summary for <c>GET /urlupload/slots</c>.
/// </summary>
public sealed record RemoteUploadSlots(long TotalSlots, long UsedSlots);

/// <summary>
/// Normalized response model for <c>GET /urlupload/actions</c>.
/// </summary>
public sealed record RemoteUploadActionResult(string Msg, int Status, string? ServerTime);

/// <summary>
/// Options for <c>GET /urlupload/actions</c>.
/// </summary>
public sealed record RemoteUploadActionsOptions(
    bool? RestartErrors = null,
    bool? ClearErrors = null,
    bool? ClearAll = null,
    string? DeleteCode = null);

/// <summary>
/// Normalized response model for <c>GET /folder/create</c>.
/// </summary>
public sealed record CreatedFolder(string FolderId);

/// <summary>
/// Normalized folder entry for <c>GET /folder/list</c>.
/// </summary>
public sealed record FolderItem(string Name, string Code, string FolderId);

/// <summary>
/// Normalized folder contents returned by <c>GET /folder/list</c>.
/// </summary>
public sealed record FolderContents(
    IReadOnlyList<FolderItem> Folders,
    IReadOnlyList<FileListItem> Files);

/// <summary>
/// Shared normalized file item returned by <c>folder/list</c>, <c>file/list</c>, and <c>search/videos</c>.
/// </summary>
public sealed record FileListItem(
    string DownloadUrl,
    string SingleImg,
    string FileCode,
    bool CanPlay,
    long Length,
    long Views,
    string Uploaded,
    bool IsPublic,
    string FolderId,
    string Title);

/// <summary>
/// Normalized paginated result for <c>GET /file/list</c>.
/// </summary>
public sealed record FileListPage(
    long TotalPages,
    long ResultsTotal,
    long Results,
    IReadOnlyList<FileListItem> Files);

/// <summary>
/// Represents the <c>created</c> filter for <c>GET /file/list</c>, accepting either a timestamp string
/// (<c>YYYY-MM-DD HH:MM:SS</c>) or a non-negative integer representing minutes ago.
/// </summary>
public readonly record struct CreatedFilter
{
    internal string? Timestamp { get; }
    internal int? MinutesAgo { get; }

    private CreatedFilter(string? timestamp, int? minutesAgo)
    {
        Timestamp = timestamp;
        MinutesAgo = minutesAgo;
    }

    /// <summary>
    /// Creates a <see cref="CreatedFilter"/> from a raw timestamp string.
    /// </summary>
    public static CreatedFilter FromTimestamp(string timestamp) => new(timestamp, null);

    /// <summary>
    /// Creates a <see cref="CreatedFilter"/> from a non-negative number of minutes ago.
    /// </summary>
    public static CreatedFilter FromMinutesAgo(int minutesAgo) => new(null, minutesAgo);

    /// <summary>
    /// Implicitly converts a timestamp string into a <see cref="CreatedFilter"/>.
    /// </summary>
    public static implicit operator CreatedFilter(string timestamp) => FromTimestamp(timestamp);

    /// <summary>
    /// Implicitly converts a minutes-ago integer into a <see cref="CreatedFilter"/>.
    /// </summary>
    public static implicit operator CreatedFilter(int minutesAgo) => FromMinutesAgo(minutesAgo);
}

/// <summary>
/// Normalized file status entry for <c>GET /file/check</c>.
/// </summary>
public sealed record FileStatusItem(string Status, string FileCode);

/// <summary>
/// Normalized detailed file info item for <c>GET /file/info</c>.
/// </summary>
public sealed record FileInfoItem(
    string SingleImg,
    int Status,
    string FileCode,
    string SplashImg,
    bool CanPlay,
    long Size,
    long Views,
    long Length,
    string Uploaded,
    string? LastView,
    string ProtectedEmbed,
    string ProtectedDownload,
    string Title);

/// <summary>
/// Normalized file image metadata for <c>GET /file/image</c>.
/// </summary>
public sealed record FileImageItem(
    int Status,
    string FileCode,
    string Title,
    string SingleImg,
    string ThumbImg,
    string SplashImg);

/// <summary>
/// Represents a remote subtitle track used by <see cref="Application.ExtrasService"/>.
/// </summary>
public sealed record SubtitleTrack(string FileUrl, string Label);

/// <summary>
/// Options for composing an embed URL via <see cref="Application.ExtrasService.BuildEmbedUrl"/>.
/// </summary>
public sealed record EmbedUrlOptions(
    string? PosterUrl = null,
    IReadOnlyList<SubtitleTrack>? Subtitles = null,
    string? SubtitleJsonUrl = null);
