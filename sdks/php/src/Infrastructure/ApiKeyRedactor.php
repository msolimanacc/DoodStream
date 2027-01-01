<?php

declare(strict_types=1);

namespace DoodStream\Sdk\Infrastructure;

final class ApiKeyRedactor
{
    public const PLACEHOLDER = '[REDACTED]';

    private function __construct() {}

    public static function redact(string $text, string $apiKey): string
    {
        if ($text === '') {
            return '';
        }

        $result = $text;

        // 1. Exact API key literal and URL-encoded variants (preserving surrounding delimiters like '&').
        if ($apiKey !== '') {
            $variants = array_unique(array_filter([
                $apiKey,
                rawurlencode($apiKey),
                urlencode($apiKey),
            ], static fn (string $v): bool => $v !== ''));
            // Replace longer variants first so encoded substrings don't partially match.
            usort($variants, static fn (string $a, string $b): int => strlen($b) <=> strlen($a));
            foreach ($variants as $variant) {
                $result = str_replace($variant, self::PLACEHOLDER, $result);
            }
        }

        // 2. Query parameters key=... and api_key=... (even if value differs from configured apiKey).
        $result = preg_replace(
            '/([?&](?:api_key|key)=)[^&\s"\'<>#]*/i',
            '${1}' . self::PLACEHOLDER,
            $result,
        ) ?? $result;

        // 3. Bare upload query string ?{api_key} (preserving trailing '&', '#', or whitespace delimiter).
        $result = preg_replace(
            '/(\/upload\/[^\s?#"\'<>]*\?)[^=&#\s"\'<>]+(?=[&#\s"\'<>]|$)/i',
            '${1}' . self::PLACEHOLDER,
            $result,
        ) ?? $result;

        // 4. JSON "api_key":"..." and "key":"..." fields (preserving the closing quote).
        $result = preg_replace(
            '/("(?:api_key|key)"\s*:\s*")((?:\\\\.|[^"\\\\])*)(")/i',
            '${1}' . self::PLACEHOLDER . '${3}',
            $result,
        ) ?? $result;

        return $result;
    }

    /**
     * Always redacts FIRST, then truncates, so a partial prefix of the API key can never leak.
     */
    public static function redactAndTruncate(string $text, string $apiKey, int $maxLength = 256): string
    {
        $redacted = self::redact($text, $apiKey);
        if ($maxLength <= 0) {
            return '';
        }
        if (function_exists('mb_strlen') && function_exists('mb_substr')) {
            if (mb_strlen($redacted, 'UTF-8') <= $maxLength) {
                return $redacted;
            }
            return mb_substr($redacted, 0, $maxLength, 'UTF-8') . '...';
        }
        if (strlen($redacted) <= $maxLength) {
            return $redacted;
        }
        return substr($redacted, 0, $maxLength) . '...';
    }
}
