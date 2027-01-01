using System.Globalization;
using System.Text.Json;
using System.Text.Json.Serialization;
using DoodStream.Sdk.Domain;

namespace DoodStream.Sdk.Infrastructure;

internal sealed class FlexibleInt32Converter : JsonConverter<int>
{
    public override int Read(ref Utf8JsonReader reader, Type typeToConvert, JsonSerializerOptions options)
    {
        return reader.TokenType switch
        {
            JsonTokenType.Number => reader.GetInt32(),
            JsonTokenType.String when int.TryParse(reader.GetString()?.Trim(), NumberStyles.Integer, CultureInfo.InvariantCulture, out var parsed) => parsed,
            _ => throw new JsonException($"Expected integer or numeric string, got {reader.TokenType}.")
        };
    }

    public override void Write(Utf8JsonWriter writer, int value, JsonSerializerOptions options) =>
        writer.WriteNumberValue(value);
}

internal sealed class FlexibleInt64Converter : JsonConverter<long>
{
    public override long Read(ref Utf8JsonReader reader, Type typeToConvert, JsonSerializerOptions options)
    {
        return reader.TokenType switch
        {
            JsonTokenType.Number => reader.GetInt64(),
            JsonTokenType.String when long.TryParse(reader.GetString()?.Trim(), NumberStyles.Integer, CultureInfo.InvariantCulture, out var parsed) => parsed,
            _ => throw new JsonException($"Expected int64 or numeric string, got {reader.TokenType}.")
        };
    }

    public override void Write(Utf8JsonWriter writer, long value, JsonSerializerOptions options) =>
        writer.WriteNumberValue(value);
}

internal sealed class FlexibleBoolConverter : JsonConverter<bool>
{
    public override bool Read(ref Utf8JsonReader reader, Type typeToConvert, JsonSerializerOptions options)
    {
        return reader.TokenType switch
        {
            JsonTokenType.True => true,
            JsonTokenType.False => false,
            JsonTokenType.Number => reader.GetInt64() != 0,
            JsonTokenType.String => ParseBoolString(reader.GetString()),
            _ => throw new JsonException($"Expected boolean, 0/1, or string boolean, got {reader.TokenType}.")
        };
    }

    public override void Write(Utf8JsonWriter writer, bool value, JsonSerializerOptions options) =>
        writer.WriteBooleanValue(value);

    private static bool ParseBoolString(string? raw)
    {
        var trimmed = raw?.Trim();
        if (string.Equals(trimmed, "true", StringComparison.OrdinalIgnoreCase) || trimmed == "1")
        {
            return true;
        }

        if (string.Equals(trimmed, "false", StringComparison.OrdinalIgnoreCase) || trimmed == "0")
        {
            return false;
        }

        throw new JsonException($"Unable to parse boolean value '{raw}'.");
    }
}

internal sealed class StorageLeftConverter : JsonConverter<StorageLeft>
{
    public override StorageLeft Read(ref Utf8JsonReader reader, Type typeToConvert, JsonSerializerOptions options)
    {
        return reader.TokenType switch
        {
            JsonTokenType.Null => new StorageLeft(null, false),
            JsonTokenType.Number => new StorageLeft(reader.GetInt64(), false),
            JsonTokenType.String => ParseStorageLeftString(reader.GetString()),
            _ => throw new JsonException($"Unexpected token for storage_left: {reader.TokenType}.")
        };
    }

    public override void Write(Utf8JsonWriter writer, StorageLeft value, JsonSerializerOptions options)
    {
        if (value.IsUnlimited)
        {
            writer.WriteStringValue("unlimited");
        }
        else if (value.Bytes.HasValue)
        {
            writer.WriteNumberValue(value.Bytes.Value);
        }
        else
        {
            writer.WriteNullValue();
        }
    }

    private static StorageLeft ParseStorageLeftString(string? raw)
    {
        var trimmed = raw?.Trim();
        if (string.IsNullOrEmpty(trimmed))
        {
            return new StorageLeft(null, false);
        }

        if (string.Equals(trimmed, "unlimited", StringComparison.OrdinalIgnoreCase))
        {
            return new StorageLeft(null, true);
        }

        if (long.TryParse(trimmed, NumberStyles.Integer, CultureInfo.InvariantCulture, out var bytes))
        {
            return new StorageLeft(bytes, false);
        }

        throw new JsonException($"Unable to parse storage_left value '{raw}'.");
    }
}

internal static class DoodStreamJson
{
    internal static readonly JsonSerializerOptions SerializerOptions = new()
    {
        Converters =
        {
            new FlexibleInt32Converter(),
            new FlexibleInt64Converter(),
            new FlexibleBoolConverter(),
            new StorageLeftConverter()
        }
    };

    public static int? TryReadEnvelopeStatus(string? body)
    {
        if (string.IsNullOrWhiteSpace(body))
        {
            return null;
        }

        try
        {
            using var doc = JsonDocument.Parse(body);
            if (doc.RootElement.ValueKind != JsonValueKind.Object)
            {
                return null;
            }

            if (doc.RootElement.TryGetProperty("status", out var statusEl))
            {
                return statusEl.Deserialize<int>(SerializerOptions);
            }

            return null;
        }
        catch (JsonException)
        {
            return null;
        }
    }

    public static AccountInfo ParseAccountInfo(DoodStreamHttpResponse response, string apiKey)
    {
        using var doc = ParseAndValidateEnvelope(response, apiKey, out _);
        var r = GetRequiredObject(doc.RootElement, "result", response.StatusCode, apiKey);
        var storageLeft = r.TryGetProperty("storage_left", out var storageEl)
            ? storageEl.Deserialize<StorageLeft>(SerializerOptions)
            : new StorageLeft(null, false);

        var premiumExpire = ReadNullableString(r, "premim_expire")
            ?? ReadNullableString(r, "premium_expire");

        return new AccountInfo(
            Email: ReadString(r, "email"),
            Balance: ReadString(r, "balance"),
            StorageUsed: ReadInt64(r, "storage_used"),
            StorageLeft: storageLeft.Bytes,
            IsStorageUnlimited: storageLeft.IsUnlimited,
            PremiumExpire: premiumExpire);
    }

    public static IReadOnlyList<AccountStat> ParseAccountStats(DoodStreamHttpResponse response, string apiKey)
    {
        using var doc = ParseAndValidateEnvelope(response, apiKey, out _);
        if (!doc.RootElement.TryGetProperty("result", out var resultEl) ||
            resultEl.ValueKind == JsonValueKind.Null)
        {
            return Array.Empty<AccountStat>();
        }

        if (resultEl.ValueKind == JsonValueKind.Object)
        {
            if (!resultEl.EnumerateObject().MoveNext())
            {
                return Array.Empty<AccountStat>();
            }

            throw CreateUnexpectedShapeException(response.StatusCode, apiKey, response.Body);
        }

        if (resultEl.ValueKind != JsonValueKind.Array)
        {
            throw CreateUnexpectedShapeException(response.StatusCode, apiKey, response.Body);
        }

        var items = new List<AccountStat>(resultEl.GetArrayLength());
        foreach (var el in resultEl.EnumerateArray())
        {
            items.Add(new AccountStat(
                ProfitViews: ReadString(el, "profit_views"),
                Downloads: ReadInt64(el, "downloads"),
                Views: ReadInt64(el, "views"),
                Day: ReadString(el, "day"),
                ProfitTotal: ReadString(el, "profit_total")));
        }

        return items;
    }

    public static IReadOnlyList<DmcaItem> ParseDmcaList(DoodStreamHttpResponse response, string apiKey)
    {
        using var doc = ParseAndValidateEnvelope(response, apiKey, out _);
        if (!TryGetArrayOrEmpty(doc.RootElement, "result", response.StatusCode, apiKey, response.Body, out var array))
        {
            return Array.Empty<DmcaItem>();
        }

        var items = new List<DmcaItem>(array.GetArrayLength());
        foreach (var el in array.EnumerateArray())
        {
            items.Add(new DmcaItem(
                ReportedOn: ReadString(el, "reported_on"),
                ProtectedDownload: ReadStringAlias(el, "protected_download", "protected_dl"),
                ProtectedEmbed: ReadString(el, "protected_embed"),
                FileCode: ReadStringAlias(el, "file_code", "filecode"),
                FolderId: ReadStringAlias(el, "fld_id", "folder_id"),
                DisabledOn: ReadString(el, "disabled_on")));
        }

        return items;
    }

    public static UploadServer ParseUploadServer(DoodStreamHttpResponse response, string apiKey)
    {
        using var doc = ParseAndValidateEnvelope(response, apiKey, out _);
        var url = doc.RootElement.TryGetProperty("result", out var resultEl) && resultEl.ValueKind == JsonValueKind.String
            ? resultEl.GetString() ?? string.Empty
            : string.Empty;

        if (string.IsNullOrWhiteSpace(url))
        {
            throw CreateUnexpectedShapeException(response.StatusCode, apiKey, response.Body);
        }

        return new UploadServer(url);
    }

    public static IReadOnlyList<UploadedFile> ParseUploadedFiles(DoodStreamHttpResponse response, string apiKey)
    {
        using var doc = ParseAndValidateEnvelope(response, apiKey, out _);
        if (!TryGetArray(doc.RootElement, "result", out var array))
        {
            throw CreateUnexpectedShapeException(response.StatusCode, apiKey, response.Body);
        }

        var items = new List<UploadedFile>(array.GetArrayLength());
        foreach (var el in array.EnumerateArray())
        {
            items.Add(new UploadedFile(
                DownloadUrl: ReadString(el, "download_url"),
                SingleImg: ReadString(el, "single_img"),
                Status: ReadInt32(el, "status"),
                FileCode: ReadStringAlias(el, "filecode", "file_code"),
                SplashImg: ReadString(el, "splash_img"),
                CanPlay: ReadBool(el, "canplay"),
                Size: ReadInt64(el, "size"),
                Length: ReadInt64(el, "length"),
                Uploaded: ReadString(el, "uploaded"),
                ProtectedEmbed: ReadString(el, "protected_embed"),
                ProtectedDownload: ReadStringAlias(el, "protected_dl", "protected_download"),
                Title: ReadString(el, "title")));
        }

        return items;
    }

    public static ClonedFile ParseClonedFile(DoodStreamHttpResponse response, string apiKey)
    {
        using var doc = ParseAndValidateEnvelope(response, apiKey, out _);
        var r = GetRequiredObject(doc.RootElement, "result", response.StatusCode, apiKey);
        return new ClonedFile(
            EmbedUrl: ReadString(r, "embed_url"),
            DownloadUrl: ReadString(r, "download_url"),
            ProtectedDownload: ReadStringAlias(r, "protected_download", "protected_dl"),
            ProtectedEmbed: ReadString(r, "protected_embed"),
            FileCode: ReadStringAlias(r, "filecode", "file_code"));
    }

    public static RemoteUploadAdded ParseRemoteUploadAdded(DoodStreamHttpResponse response, string apiKey)
    {
        using var doc = ParseAndValidateEnvelope(response, apiKey, out _);
        var root = doc.RootElement;
        var r = GetRequiredObject(root, "result", response.StatusCode, apiKey);
        return new RemoteUploadAdded(
            FileCode: ReadStringAlias(r, "filecode", "file_code"),
            NewTitle: ReadString(root, "new_title"),
            TotalSlots: ReadInt64(root, "total_slots"),
            UsedSlots: ReadInt64(root, "used_slots"));
    }

    public static IReadOnlyList<RemoteUploadItem> ParseRemoteUploadList(DoodStreamHttpResponse response, string apiKey)
    {
        using var doc = ParseAndValidateEnvelope(response, apiKey, out _);
        if (!TryGetArrayOrEmpty(doc.RootElement, "result", response.StatusCode, apiKey, response.Body, out var array))
        {
            return Array.Empty<RemoteUploadItem>();
        }

        var items = new List<RemoteUploadItem>(array.GetArrayLength());
        foreach (var el in array.EnumerateArray())
        {
            items.Add(new RemoteUploadItem(
                BytesTotal: ReadInt64(el, "bytes_total"),
                Created: ReadString(el, "created"),
                RemoteUrl: ReadString(el, "remote_url"),
                Status: ReadString(el, "status"),
                FileCode: ReadStringAlias(el, "file_code", "filecode"),
                BytesDownloaded: ReadInt64(el, "bytes_downloaded"),
                FolderId: ReadStringAlias(el, "folder_id", "fld_id")));
        }

        return items;
    }

    public static RemoteUploadSlots ParseRemoteUploadSlots(DoodStreamHttpResponse response, string apiKey)
    {
        using var doc = ParseAndValidateEnvelope(response, apiKey, out _);
        var root = doc.RootElement;
        return new RemoteUploadSlots(
            TotalSlots: ReadInt64(root, "total_slots"),
            UsedSlots: ReadInt64(root, "used_slots"));
    }

    public static RemoteUploadActionResult ParseRemoteUploadActionResult(DoodStreamHttpResponse response, string apiKey)
    {
        using var doc = ParseAndValidateEnvelope(response, apiKey, out var meta);
        return new RemoteUploadActionResult(meta.Msg, meta.Status, meta.ServerTime);
    }

    public static CreatedFolder ParseCreatedFolder(DoodStreamHttpResponse response, string apiKey)
    {
        using var doc = ParseAndValidateEnvelope(response, apiKey, out _);
        var r = GetRequiredObject(doc.RootElement, "result", response.StatusCode, apiKey);
        return new CreatedFolder(ReadStringAlias(r, "fld_id", "folder_id"));
    }

    public static bool ParseBooleanResult(DoodStreamHttpResponse response, string apiKey)
    {
        using var doc = ParseAndValidateEnvelope(response, apiKey, out _);
        if (!doc.RootElement.TryGetProperty("result", out var resultEl))
        {
            throw CreateUnexpectedShapeException(response.StatusCode, apiKey, response.Body);
        }

        return resultEl.Deserialize<bool>(SerializerOptions);
    }

    public static FolderContents ParseFolderContents(DoodStreamHttpResponse response, string apiKey)
    {
        using var doc = ParseAndValidateEnvelope(response, apiKey, out _);
        var r = GetRequiredObject(doc.RootElement, "result", response.StatusCode, apiKey);

        var folders = new List<FolderItem>();
        if (TryGetArray(r, "folders", out var folderArray))
        {
            foreach (var el in folderArray.EnumerateArray())
            {
                folders.Add(new FolderItem(
                    Name: ReadString(el, "name"),
                    Code: ReadString(el, "code"),
                    FolderId: ReadStringAlias(el, "fld_id", "folder_id")));
            }
        }

        var files = TryGetArray(r, "files", out var fileArray)
            ? ParseFileListItems(fileArray)
            : Array.Empty<FileListItem>();

        return new FolderContents(folders, files);
    }

    public static FileListPage ParseFileListPage(DoodStreamHttpResponse response, string apiKey)
    {
        using var doc = ParseAndValidateEnvelope(response, apiKey, out _);
        var r = GetRequiredObject(doc.RootElement, "result", response.StatusCode, apiKey);

        var files = TryGetArray(r, "files", out var fileArray)
            ? ParseFileListItems(fileArray)
            : Array.Empty<FileListItem>();

        return new FileListPage(
            TotalPages: ReadInt64(r, "total_pages"),
            ResultsTotal: ReadInt64(r, "results_total"),
            Results: ReadInt64(r, "results"),
            Files: files);
    }

    public static IReadOnlyList<FileStatusItem> ParseFileStatusList(DoodStreamHttpResponse response, string apiKey)
    {
        using var doc = ParseAndValidateEnvelope(response, apiKey, out _);
        if (!TryGetArrayOrEmpty(doc.RootElement, "result", response.StatusCode, apiKey, response.Body, out var array))
        {
            return Array.Empty<FileStatusItem>();
        }

        var items = new List<FileStatusItem>(array.GetArrayLength());
        foreach (var el in array.EnumerateArray())
        {
            items.Add(new FileStatusItem(
                Status: ReadString(el, "status"),
                FileCode: ReadStringAlias(el, "filecode", "file_code")));
        }

        return items;
    }

    public static IReadOnlyList<FileInfoItem> ParseFileInfoList(DoodStreamHttpResponse response, string apiKey)
    {
        using var doc = ParseAndValidateEnvelope(response, apiKey, out _);
        if (!TryGetArrayOrEmpty(doc.RootElement, "result", response.StatusCode, apiKey, response.Body, out var array))
        {
            return Array.Empty<FileInfoItem>();
        }

        var items = new List<FileInfoItem>(array.GetArrayLength());
        foreach (var el in array.EnumerateArray())
        {
            items.Add(new FileInfoItem(
                SingleImg: ReadString(el, "single_img"),
                Status: ReadInt32(el, "status"),
                FileCode: ReadStringAlias(el, "filecode", "file_code"),
                SplashImg: ReadString(el, "splash_img"),
                CanPlay: ReadBool(el, "canplay"),
                Size: ReadInt64(el, "size"),
                Views: ReadInt64(el, "views"),
                Length: ReadInt64(el, "length"),
                Uploaded: ReadString(el, "uploaded"),
                LastView: ReadNullableString(el, "last_view"),
                ProtectedEmbed: ReadString(el, "protected_embed"),
                ProtectedDownload: ReadStringAlias(el, "protected_dl", "protected_download"),
                Title: ReadString(el, "title")));
        }

        return items;
    }

    public static IReadOnlyList<FileImageItem> ParseFileImageList(DoodStreamHttpResponse response, string apiKey)
    {
        using var doc = ParseAndValidateEnvelope(response, apiKey, out _);
        if (!TryGetArrayOrEmpty(doc.RootElement, "result", response.StatusCode, apiKey, response.Body, out var array))
        {
            return Array.Empty<FileImageItem>();
        }

        var items = new List<FileImageItem>(array.GetArrayLength());
        foreach (var el in array.EnumerateArray())
        {
            items.Add(new FileImageItem(
                Status: ReadInt32(el, "status"),
                FileCode: ReadStringAlias(el, "filecode", "file_code"),
                Title: ReadString(el, "title"),
                SingleImg: ReadString(el, "single_img"),
                ThumbImg: ReadString(el, "thumb_img"),
                SplashImg: ReadString(el, "splash_img")));
        }

        return items;
    }

    public static IReadOnlyList<FileListItem> ParseSearchVideos(DoodStreamHttpResponse response, string apiKey)
    {
        using var doc = ParseAndValidateEnvelope(response, apiKey, out _);
        if (!doc.RootElement.TryGetProperty("result", out var resultEl) ||
            resultEl.ValueKind == JsonValueKind.Null)
        {
            return Array.Empty<FileListItem>();
        }

        if (resultEl.ValueKind == JsonValueKind.Array)
        {
            return ParseFileListItems(resultEl);
        }

        if (resultEl.ValueKind == JsonValueKind.String)
        {
            var normalized = resultEl.GetString()?.Trim();
            if (string.IsNullOrEmpty(normalized) ||
                string.Equals(normalized, "true", StringComparison.OrdinalIgnoreCase) ||
                string.Equals(normalized, "false", StringComparison.OrdinalIgnoreCase))
            {
                return Array.Empty<FileListItem>();
            }

            throw CreateUnexpectedShapeException(response.StatusCode, apiKey, response.Body);
        }

        if (resultEl.ValueKind == JsonValueKind.Object && !resultEl.EnumerateObject().MoveNext())
        {
            return Array.Empty<FileListItem>();
        }

        throw CreateUnexpectedShapeException(response.StatusCode, apiKey, response.Body);
    }

    private static IReadOnlyList<FileListItem> ParseFileListItems(JsonElement array)
    {
        var items = new List<FileListItem>(array.GetArrayLength());
        foreach (var el in array.EnumerateArray())
        {
            items.Add(new FileListItem(
                DownloadUrl: ReadString(el, "download_url"),
                SingleImg: ReadString(el, "single_img"),
                FileCode: ReadStringAlias(el, "file_code", "filecode"),
                CanPlay: ReadBool(el, "canplay"),
                Length: ReadInt64(el, "length"),
                Views: ReadInt64(el, "views"),
                Uploaded: ReadString(el, "uploaded"),
                IsPublic: ReadBool(el, "public"),
                FolderId: ReadStringAlias(el, "fld_id", "folder_id"),
                Title: ReadString(el, "title")));
        }

        return items;
    }

    private static JsonDocument ParseAndValidateEnvelope(
        DoodStreamHttpResponse response,
        string apiKey,
        out ResponseMetadata metadata)
    {
        JsonDocument doc;
        try
        {
            doc = JsonDocument.Parse(response.Body);
        }
        catch (JsonException)
        {
            var snippet = ApiKeyRedactor.CreateSnippet(response.Body, apiKey);
            throw CreateNonJsonException(response, snippet);
        }

        if (doc.RootElement.ValueKind != JsonValueKind.Object)
        {
            var snippet = ApiKeyRedactor.CreateSnippet(response.Body, apiKey);
            doc.Dispose();
            throw CreateNonJsonException(response, snippet);
        }

        try
        {
            var root = doc.RootElement;
            var msg = ApiKeyRedactor.Redact(ReadString(root, "msg"), apiKey);
            var serverTime = ReadNullableString(root, "server_time");
            var httpOk = response.StatusCode is >= 200 and <= 299;
            var hasStatus = root.TryGetProperty("status", out var statusEl) && statusEl.ValueKind != JsonValueKind.Null;
            if (httpOk && !hasStatus)
            {
                var snippet = ApiKeyRedactor.CreateSnippet(response.Body, apiKey);
                doc.Dispose();
                if (IsAuthFailureMessage(msg))
                {
                    var authDisplay = string.IsNullOrWhiteSpace(msg)
                        ? $"DoodStream authentication failed (HTTP {response.StatusCode})."
                        : $"DoodStream authentication failed (HTTP {response.StatusCode}): {msg}";
                    throw new AuthenticationException(authDisplay, response.StatusCode, msg, serverTime);
                }

                var missingStatusMessage = msg.Length > 0
                    ? $"DoodStream API response is missing required 'status' field (HTTP {response.StatusCode}): {msg}"
                    : $"DoodStream API response is missing required 'status' field (HTTP {response.StatusCode}): {snippet}";
                throw new ApiException(
                    response.StatusCode,
                    missingStatusMessage,
                    serverTime,
                    rawBodySnippet: snippet);
            }

            var envelopeStatus = hasStatus
                ? statusEl.Deserialize<int>(SerializerOptions)
                : response.StatusCode;

            metadata = new ResponseMetadata(envelopeStatus, msg, serverTime);

            if (!httpOk || envelopeStatus != 200)
            {
                var effectiveStatus = !httpOk
                    ? (hasStatus && envelopeStatus is 401 or 403 or 404 or 429
                        ? envelopeStatus
                        : response.StatusCode)
                    : envelopeStatus;
                doc.Dispose();
                throw MapStatusException(effectiveStatus, msg, serverTime, response.RetryAfter);
            }

            return doc;
        }
        catch (JsonException)
        {
            doc.Dispose();
            var snippet = ApiKeyRedactor.CreateSnippet(response.Body, apiKey);
            throw new ApiException(
                response.StatusCode,
                $"Failed to parse DoodStream response envelope: {snippet}",
                serverTime: null,
                rawBodySnippet: snippet);
        }
    }

    private static DoodStreamException CreateNonJsonException(
        DoodStreamHttpResponse response,
        string snippet)
    {
        var message = string.IsNullOrEmpty(snippet)
            ? $"Unexpected non-JSON response (HTTP {response.StatusCode})."
            : $"Unexpected non-JSON response (HTTP {response.StatusCode}): {snippet}";

        return response.StatusCode switch
        {
            401 or 403 => new AuthenticationException(message, response.StatusCode, snippet),
            404 => new NotFoundException(message, response.StatusCode, snippet),
            429 => new RateLimitException(message, response.RetryAfter, response.StatusCode, snippet),
            _ => new ApiException(response.StatusCode, message, serverTime: null, rawBodySnippet: snippet)
        };
    }

    private static bool IsAuthFailureMessage(string msg) =>
        msg.Contains("invalid key", StringComparison.OrdinalIgnoreCase) ||
        msg.Contains("invalid api key", StringComparison.OrdinalIgnoreCase) ||
        msg.Contains("wrong auth", StringComparison.OrdinalIgnoreCase);

    private static DoodStreamException MapStatusException(
        int status,
        string msg,
        string? serverTime,
        TimeSpan? retryAfter)
    {
        var display = string.IsNullOrWhiteSpace(msg)
            ? $"DoodStream API error (status {status})."
            : $"DoodStream API error (status {status}): {msg}";

        if (status is 401 or 403 || IsAuthFailureMessage(msg))
        {
            return new AuthenticationException(display, status, msg, serverTime);
        }

        if (status == 429)
        {
            return new RateLimitException(display, retryAfter, status, msg, serverTime);
        }

        if (status == 404)
        {
            return new NotFoundException(display, status, msg, serverTime);
        }

        return new ApiException(status, msg.Length > 0 ? msg : display, serverTime);
    }

    private static ApiException CreateUnexpectedShapeException(int statusCode, string apiKey, string body)
    {
        var snippet = ApiKeyRedactor.CreateSnippet(body, apiKey);
        return new ApiException(
            statusCode,
            $"Unexpected DoodStream JSON payload shape: {snippet}",
            serverTime: null,
            rawBodySnippet: snippet);
    }

    private static JsonElement GetRequiredObject(JsonElement parent, string propertyName, int statusCode, string apiKey)
    {
        if (!parent.TryGetProperty(propertyName, out var el) || el.ValueKind != JsonValueKind.Object)
        {
            throw CreateUnexpectedShapeException(statusCode, apiKey, parent.GetRawText());
        }

        return el;
    }

    private static bool TryGetArray(JsonElement parent, string propertyName, out JsonElement array)
    {
        if (parent.TryGetProperty(propertyName, out array) && array.ValueKind == JsonValueKind.Array)
        {
            return true;
        }

        array = default;
        return false;
    }

    private static bool TryGetArrayOrEmpty(
        JsonElement parent,
        string propertyName,
        int statusCode,
        string apiKey,
        string body,
        out JsonElement array)
    {
        if (!parent.TryGetProperty(propertyName, out var el) || el.ValueKind == JsonValueKind.Null)
        {
            array = default;
            return false;
        }

        if (el.ValueKind == JsonValueKind.Array)
        {
            array = el;
            return true;
        }

        throw CreateUnexpectedShapeException(statusCode, apiKey, body);
    }

    private static string ReadString(JsonElement el, string name)
    {
        if (!el.TryGetProperty(name, out var prop) || prop.ValueKind == JsonValueKind.Null)
        {
            return string.Empty;
        }

        return prop.ValueKind switch
        {
            JsonValueKind.String => prop.GetString() ?? string.Empty,
            JsonValueKind.Number => prop.GetRawText(),
            JsonValueKind.True => "true",
            JsonValueKind.False => "false",
            _ => string.Empty
        };
    }

    private static string ReadStringAlias(JsonElement el, string primary, string fallback)
    {
        if (el.TryGetProperty(primary, out var p) && p.ValueKind != JsonValueKind.Null)
        {
            return p.ValueKind == JsonValueKind.String ? p.GetString() ?? string.Empty : p.GetRawText();
        }

        return ReadString(el, fallback);
    }

    private static string? ReadNullableString(JsonElement el, string name)
    {
        if (!el.TryGetProperty(name, out var prop) || prop.ValueKind == JsonValueKind.Null)
        {
            return null;
        }

        var value = prop.ValueKind == JsonValueKind.String ? prop.GetString() : prop.GetRawText();
        return string.IsNullOrEmpty(value) ? null : value;
    }

    private static int ReadInt32(JsonElement el, string name) =>
        el.TryGetProperty(name, out var prop) && prop.ValueKind != JsonValueKind.Null
            ? prop.Deserialize<int>(SerializerOptions)
            : 0;

    private static long ReadInt64(JsonElement el, string name) =>
        el.TryGetProperty(name, out var prop) && prop.ValueKind != JsonValueKind.Null
            ? prop.Deserialize<long>(SerializerOptions)
            : 0L;

    private static bool ReadBool(JsonElement el, string name) =>
        el.TryGetProperty(name, out var prop) && prop.ValueKind != JsonValueKind.Null
            && prop.Deserialize<bool>(SerializerOptions);
}
