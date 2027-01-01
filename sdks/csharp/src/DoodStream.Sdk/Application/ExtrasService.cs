using System.Text;
using DoodStream.Sdk.Domain;

namespace DoodStream.Sdk.Application;

/// <summary>
/// Pure, zero-network URL builders for DoodStream embed extras (posters and remote subtitles).
/// </summary>
public sealed class ExtrasService
{
    private readonly string _embedBaseUrl;

    /// <summary>
    /// Initializes a new instance of <see cref="ExtrasService"/> using the specified embed base URL.
    /// </summary>
    public ExtrasService(string embedBaseUrl = DoodStreamConfig.DefaultEmbedBaseUrl)
    {
        ValidateHttpUrl(embedBaseUrl, nameof(embedBaseUrl));
        _embedBaseUrl = embedBaseUrl.Trim().TrimEnd('/');
    }

    /// <summary>
    /// Builds an embed URL with a custom remote splash/poster image (<c>c_poster</c>).
    /// </summary>
    public string BuildRemoteSplashUrl(string fileCodeOrEmbedPath, string posterUrl)
    {
        var code = ExtractFileCode(fileCodeOrEmbedPath);
        ValidateHttpUrl(posterUrl, nameof(posterUrl));
        return $"{_embedBaseUrl}/e/{Uri.EscapeDataString(code)}?c_poster={Uri.EscapeDataString(posterUrl)}";
    }

    /// <summary>
    /// Builds an embed URL with indexed remote subtitle tracks (<c>c1_file</c>, <c>c1_label</c>, ...).
    /// </summary>
    public string BuildRemoteSubtitlesUrl(
        string fileCodeOrEmbedPath,
        IReadOnlyList<SubtitleTrack> subtitles)
    {
        var code = ExtractFileCode(fileCodeOrEmbedPath);
        var query = BuildSubtitlesQuery(subtitles);
        return $"{_embedBaseUrl}/e/{Uri.EscapeDataString(code)}?{query}";
    }

    /// <summary>
    /// Builds an embed URL referencing a remote subtitle JSON manifest (<c>subtitle_json</c>).
    /// </summary>
    public string BuildRemoteSubtitleJsonUrl(string fileCodeOrEmbedPath, string subtitleJsonUrl)
    {
        var code = ExtractFileCode(fileCodeOrEmbedPath);
        ValidateHttpUrl(subtitleJsonUrl, nameof(subtitleJsonUrl));
        return $"{_embedBaseUrl}/e/{Uri.EscapeDataString(code)}?subtitle_json={Uri.EscapeDataString(subtitleJsonUrl)}";
    }

    /// <summary>
    /// Composes an embed URL combining an optional poster URL with either <see cref="EmbedUrlOptions.Subtitles"/>
    /// or <see cref="EmbedUrlOptions.SubtitleJsonUrl"/> (mutually exclusive).
    /// </summary>
    public string BuildEmbedUrl(string fileCodeOrEmbedPath, EmbedUrlOptions options)
    {
        var code = ExtractFileCode(fileCodeOrEmbedPath);
        if (options is null)
        {
            throw new ValidationException("options cannot be null.");
        }

        if (options.Subtitles is not null && options.SubtitleJsonUrl is not null)
        {
            throw new ValidationException("Subtitles and SubtitleJsonUrl cannot both be specified at the same time.");
        }

        var parts = new List<string>();
        if (options.PosterUrl is not null)
        {
            ValidateHttpUrl(options.PosterUrl, nameof(options.PosterUrl));
            parts.Add($"c_poster={Uri.EscapeDataString(options.PosterUrl)}");
        }

        if (options.Subtitles is not null)
        {
            parts.Add(BuildSubtitlesQuery(options.Subtitles));
        }
        else if (options.SubtitleJsonUrl is not null)
        {
            ValidateHttpUrl(options.SubtitleJsonUrl, nameof(options.SubtitleJsonUrl));
            parts.Add($"subtitle_json={Uri.EscapeDataString(options.SubtitleJsonUrl)}");
        }

        var baseEmbed = $"{_embedBaseUrl}/e/{Uri.EscapeDataString(code)}";
        return parts.Count == 0 ? baseEmbed : $"{baseEmbed}?{string.Join('&', parts)}";
    }

    private static string ExtractFileCode(string? input)
    {
        if (string.IsNullOrWhiteSpace(input))
        {
            throw new ValidationException("fileCodeOrEmbedPath is required and cannot be empty or whitespace.");
        }

        var trimmed = input.Trim();

        // Support protocol-relative URLs like "//dood.re/e/abc123"
        if (trimmed.StartsWith("//", StringComparison.Ordinal))
        {
            trimmed = "https:" + trimmed;
        }

        string pathPart;
        if (Uri.TryCreate(trimmed, UriKind.Absolute, out var absoluteUri) &&
            (absoluteUri.Scheme == Uri.UriSchemeHttp || absoluteUri.Scheme == Uri.UriSchemeHttps))
        {
            pathPart = absoluteUri.AbsolutePath;
        }
        else
        {
            var queryIndex = trimmed.IndexOfAny(['?', '#']);
            pathPart = queryIndex >= 0 ? trimmed[..queryIndex] : trimmed;
        }

        var normalized = pathPart.Trim().Trim('/');
        if (normalized.StartsWith("e/", StringComparison.OrdinalIgnoreCase))
        {
            normalized = normalized[2..];
        }

        // Reject paths containing extra segments or remaining whitespace
        var slashIndex = normalized.IndexOf('/');
        if (slashIndex >= 0)
        {
            normalized = normalized[..slashIndex];
        }

        if (string.IsNullOrWhiteSpace(normalized))
        {
            throw new ValidationException("Could not extract a valid file code from fileCodeOrEmbedPath.");
        }

        return normalized;
    }

    private static string BuildSubtitlesQuery(IReadOnlyList<SubtitleTrack>? subtitles)
    {
        if (subtitles is null || subtitles.Count == 0)
        {
            throw new ValidationException("At least one subtitle track is required.");
        }

        var sb = new StringBuilder();
        for (var i = 0; i < subtitles.Count; i++)
        {
            var track = subtitles[i];
            if (track is null)
            {
                throw new ValidationException($"Subtitle track at index {i} cannot be null.");
            }

            ValidateHttpUrl(track.FileUrl, $"subtitles[{i}].FileUrl");
            if (string.IsNullOrWhiteSpace(track.Label))
            {
                throw new ValidationException($"subtitles[{i}].Label is required and cannot be empty or whitespace.");
            }

            if (i > 0)
            {
                sb.Append('&');
            }

            var index = i + 1;
            sb.Append('c').Append(index).Append("_file=").Append(Uri.EscapeDataString(track.FileUrl));
            sb.Append('&');
            sb.Append('c').Append(index).Append("_label=").Append(Uri.EscapeDataString(track.Label));
        }

        return sb.ToString();
    }

    private static void ValidateHttpUrl(string? url, string paramName)
    {
        if (string.IsNullOrWhiteSpace(url) ||
            !Uri.TryCreate(url.Trim(), UriKind.Absolute, out var uri) ||
            (uri.Scheme != Uri.UriSchemeHttp && uri.Scheme != Uri.UriSchemeHttps))
        {
            throw new ValidationException($"{paramName} must be a valid absolute HTTP or HTTPS URL.");
        }
    }
}
