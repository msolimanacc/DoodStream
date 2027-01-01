<?php

declare(strict_types=1);

namespace DoodStream\Sdk\Domain;

final class DoodStreamConfig implements \Stringable
{
    public const DEFAULT_BASE_URL = 'https://doodapi.co/api';
    public const DEFAULT_EMBED_BASE_URL = 'https://dood.so';
    public const DEFAULT_TIMEOUT_SECONDS = 30.0;
    public const DEFAULT_UPLOAD_TIMEOUT_SECONDS = 600.0;
    public const DEFAULT_MAX_ERROR_SNIPPET_LENGTH = 256;

    public readonly string $apiKey;
    public readonly string $baseUrl;
    public readonly string $embedBaseUrl;
    public readonly float $timeoutSeconds;
    public readonly float $uploadTimeoutSeconds;
    public readonly RetryPolicy $retryPolicy;
    public readonly ?RateLimiterInterface $rateLimiter;
    public readonly int $maxErrorSnippetLength;

    public function __construct(
        #[\SensitiveParameter]
        string $apiKey,
        string $baseUrl = self::DEFAULT_BASE_URL,
        string $embedBaseUrl = self::DEFAULT_EMBED_BASE_URL,
        float $timeoutSeconds = self::DEFAULT_TIMEOUT_SECONDS,
        float $uploadTimeoutSeconds = self::DEFAULT_UPLOAD_TIMEOUT_SECONDS,
        ?RetryPolicy $retryPolicy = null,
        ?RateLimiterInterface $rateLimiter = null,
        int $maxErrorSnippetLength = self::DEFAULT_MAX_ERROR_SNIPPET_LENGTH,
    ) {
        $trimmedKey = trim($apiKey);
        if ($trimmedKey === '') {
            throw new ValidationException('apiKey', 'apiKey must not be empty.');
        }
        if (!is_finite($timeoutSeconds) || $timeoutSeconds <= 0.0) {
            throw new ValidationException('timeoutSeconds', 'timeoutSeconds must be positive and finite.');
        }
        if (!is_finite($uploadTimeoutSeconds) || $uploadTimeoutSeconds <= 0.0) {
            throw new ValidationException('uploadTimeoutSeconds', 'uploadTimeoutSeconds must be positive and finite.');
        }
        if ($maxErrorSnippetLength <= 0) {
            throw new ValidationException('maxErrorSnippetLength', 'maxErrorSnippetLength must be positive.');
        }

        $this->apiKey = $trimmedKey;
        $this->baseUrl = self::normalizeHttpUrl($baseUrl, 'baseUrl');
        $this->embedBaseUrl = self::normalizeHttpUrl($embedBaseUrl, 'embedBaseUrl');
        $this->timeoutSeconds = $timeoutSeconds;
        $this->uploadTimeoutSeconds = $uploadTimeoutSeconds;
        $this->retryPolicy = $retryPolicy ?? RetryPolicy::default();
        $this->rateLimiter = $rateLimiter;
        $this->maxErrorSnippetLength = $maxErrorSnippetLength;
    }

    /** @return array<string, mixed> */
    public function __debugInfo(): array
    {
        return [
            'apiKey' => '[REDACTED]',
            'baseUrl' => $this->baseUrl,
            'embedBaseUrl' => $this->embedBaseUrl,
            'timeoutSeconds' => $this->timeoutSeconds,
            'uploadTimeoutSeconds' => $this->uploadTimeoutSeconds,
            'retryPolicy' => $this->retryPolicy,
            'rateLimiter' => $this->rateLimiter,
            'maxErrorSnippetLength' => $this->maxErrorSnippetLength,
        ];
    }

    public function __toString(): string
    {
        return sprintf(
            'DoodStreamConfig(apiKey=[REDACTED], baseUrl=%s, embedBaseUrl=%s, timeoutSeconds=%.1f, uploadTimeoutSeconds=%.1f, maxRetries=%d)',
            $this->baseUrl,
            $this->embedBaseUrl,
            $this->timeoutSeconds,
            $this->uploadTimeoutSeconds,
            $this->retryPolicy->maxRetries,
        );
    }

    private static function normalizeHttpUrl(string $url, string $field): string
    {
        $trimmed = trim($url);
        if ($trimmed === '' || preg_match('/[\x00-\x1F\x7F]/', $trimmed) === 1) {
            throw new ValidationException($field, "{$field} must be a valid absolute HTTP or HTTPS URL.");
        }
        $parts = parse_url($trimmed);
        if (
            !is_array($parts)
            || !isset($parts['scheme'], $parts['host'])
            || !in_array(strtolower($parts['scheme']), ['http', 'https'], true)
            || $parts['host'] === ''
        ) {
            throw new ValidationException($field, "{$field} must be a valid absolute HTTP or HTTPS URL.");
        }
        return rtrim($trimmed, '/');
    }
}
