<?php

declare(strict_types=1);

namespace DoodStream\Sdk\Infrastructure;

use DoodStream\Sdk\Domain\HttpResponse;
use DoodStream\Sdk\Domain\HttpTransportInterface;
use DoodStream\Sdk\Domain\RateLimiterInterface;
use DoodStream\Sdk\Domain\RetryPolicy;
use DoodStream\Sdk\Domain\SleeperInterface;
use DoodStream\Sdk\Domain\TransportException;

final class RetryingHttpTransport implements HttpTransportInterface
{
    /** @var (callable(): float)|null */
    private readonly mixed $jitterRandom;

    /**
     * @param (callable(): float)|null $jitterRandom Returns a float in [0.0, 1.0)
     */
    public function __construct(
        private readonly HttpTransportInterface $inner,
        private readonly RetryPolicy $policy,
        private readonly SleeperInterface $sleeper,
        private readonly ?RateLimiterInterface $rateLimiter,
        private readonly string $apiKey,
        ?callable $jitterRandom = null,
    ) {
        $this->jitterRandom = $jitterRandom;
    }

    /**
     * @param array<string, string> $query
     */
    public function get(string $path, array $query, bool $idempotent): HttpResponse
    {
        $maxAttempts = 1 + $this->policy->maxRetries;
        for ($attempt = 0; $attempt < $maxAttempts; $attempt++) {
            $this->rateLimiter?->acquire();

            try {
                $response = $this->inner->get($path, $query, $idempotent);
            } catch (TransportException $e) {
                if (!$idempotent || $attempt >= $this->policy->maxRetries) {
                    throw new TransportException(ApiKeyRedactor::redact($e->getMessage(), $this->apiKey));
                }
                $this->sleeper->sleepMs($this->computeDelayMs($attempt, null));
                continue;
            }

            $effectiveStatus = DoodStreamJson::extractEffectiveStatus($response);
            $isRetryable = $effectiveStatus === 429
                || ($idempotent && $effectiveStatus >= 500 && $effectiveStatus <= 599);

            if (!$isRetryable || $attempt >= $this->policy->maxRetries) {
                return $response;
            }

            $this->sleeper->sleepMs($this->computeDelayMs($attempt, $response->getHeaderLine('Retry-After')));
        }

        throw new \LogicException('Unreachable retry loop exit.');
    }

    /**
     * @param array<string, string> $fields
     * @param \Psr\Http\Message\StreamInterface|resource|null $fileStream
     * @param (callable(): (\Psr\Http\Message\StreamInterface|resource))|null $streamFactory
     */
    public function postMultipart(
        string $url,
        array $fields,
        string $fileFieldName,
        mixed $fileStream,
        string $filename,
        ?string $contentType = null,
        bool $replayable = false,
        ?callable $streamFactory = null,
    ): HttpResponse {
        $canRetry = $replayable && $streamFactory !== null;
        $maxAttempts = $canRetry ? (1 + $this->policy->maxRetries) : 1;

        for ($attempt = 0; $attempt < $maxAttempts; $attempt++) {
            $this->rateLimiter?->acquire();

            // On attempt 0 use $fileStream if provided; on subsequent replayable attempts
            // always obtain a fresh/rewound stream from $streamFactory.
            $attemptStream = $attempt === 0 ? $fileStream : null;
            $response = $this->inner->postMultipart(
                url: $url,
                fields: $fields,
                fileFieldName: $fileFieldName,
                fileStream: $attemptStream,
                filename: $filename,
                contentType: $contentType,
                replayable: $replayable,
                streamFactory: $streamFactory,
            );

            $effectiveStatus = DoodStreamJson::extractEffectiveStatus($response);
            // POST uploads retry ONLY on 429 and ONLY when replayable (never on 5xx or TransportException).
            if ($effectiveStatus !== 429 || !$canRetry || $attempt >= $this->policy->maxRetries) {
                return $response;
            }

            $this->sleeper->sleepMs($this->computeDelayMs($attempt, $response->getHeaderLine('Retry-After')));
        }

        throw new \LogicException('Unreachable upload retry loop exit.');
    }

    private function computeDelayMs(int $attempt, ?string $retryAfterHeader): int
    {
        $maxDelayMs = $this->policy->maxDelayMs;
        $retryAfterMs = $this->parseRetryAfterMs($retryAfterHeader, $maxDelayMs);
        if ($retryAfterMs !== null) {
            return $retryAfterMs;
        }

        $base = (float) $this->policy->baseDelayMs;
        $raw = $base * (2.0 ** $attempt);
        if (!is_finite($raw) || $raw >= (float) $maxDelayMs) {
            $capped = (float) $maxDelayMs;
        } else {
            $capped = max(0.0, $raw);
        }

        if ($this->policy->jitterFactor > 0.0 && $capped > 0.0) {
            $rand = $this->jitterRandom !== null
                ? max(0.0, min(1.0, (float) ($this->jitterRandom)()))
                : (mt_rand(0, 1_000_000) / 1_000_000.0);
            $capped = min((float) $maxDelayMs, $capped * (1.0 + ($rand * $this->policy->jitterFactor)));
        }

        return (int) round($capped);
    }

    /**
     * Parses Retry-After header (numeric seconds or HTTP-date) with strict
     * NaN, Inf, -Inf, negative, and overflow guards.
     */
    private function parseRetryAfterMs(?string $header, int $maxDelayMs): ?int
    {
        if ($header === null) {
            return null;
        }
        $trimmed = trim($header);
        if ($trimmed === '') {
            return null;
        }

        $maxSeconds = $maxDelayMs / 1000.0;

        if (is_numeric($trimmed)) {
            $seconds = (float) $trimmed;
            if (!is_finite($seconds) || $seconds < 0.0) {
                return null;
            }
            if ($seconds >= $maxSeconds) {
                return $maxDelayMs;
            }
            return (int) ceil($seconds * 1000.0);
        }

        // Reject literal NaN / Inf / -Inf / Infinity strings explicitly.
        $lower = strtolower($trimmed);
        if (in_array($lower, ['nan', 'inf', '-inf', '+inf', 'infinity', '-infinity', '+infinity'], true)) {
            return null;
        }

        // Try RFC 7231 / HTTP-date formats.
        $parsed = \DateTimeImmutable::createFromFormat(\DateTimeInterface::RFC7231, $trimmed);
        if ($parsed === false) {
            $timestamp = strtotime($trimmed);
            if ($timestamp === false) {
                return null;
            }
            $diffSeconds = (float) ($timestamp - time());
        } else {
            $diffSeconds = (float) ($parsed->getTimestamp() - time());
        }

        if (!is_finite($diffSeconds) || $diffSeconds <= 0.0) {
            return 0;
        }
        if ($diffSeconds >= $maxSeconds) {
            return $maxDelayMs;
        }
        return (int) ceil($diffSeconds * 1000.0);
    }
}
