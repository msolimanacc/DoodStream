using DoodStream.Sdk.Domain;

namespace DoodStream.Sdk.Infrastructure;

/// <summary>
/// Redacts DoodStream API keys from URLs, error messages, and truncated response snippets.
/// </summary>
internal static class ApiKeyRedactor
{
    public const string RedactedValue = DoodStreamException.RedactedMarker;

    public static string Redact(string? input, string? apiKey = null)
    {
        if (string.IsNullOrEmpty(input))
        {
            return string.Empty;
        }

        var result = input;
        if (!string.IsNullOrEmpty(apiKey))
        {
            result = result.Replace(apiKey, RedactedValue, StringComparison.Ordinal);
            var escaped = Uri.EscapeDataString(apiKey);
            if (!string.Equals(escaped, apiKey, StringComparison.Ordinal))
            {
                result = result.Replace(escaped, RedactedValue, StringComparison.Ordinal);
            }
        }

        return DoodStreamException.RedactPatterns(result);
    }

    public static string CreateSnippet(string? body, string? apiKey = null, int maxLength = 256)
    {
        if (string.IsNullOrWhiteSpace(body))
        {
            return string.Empty;
        }

        var normalized = string.Join(' ', body.Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries));
        var redacted = Redact(normalized, apiKey);
        if (redacted.Length <= maxLength)
        {
            return redacted;
        }

        return string.Concat(redacted.AsSpan(0, maxLength), "...");
    }
}
