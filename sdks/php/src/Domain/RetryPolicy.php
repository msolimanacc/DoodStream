<?php

declare(strict_types=1);

namespace DoodStream\Sdk\Domain;

final readonly class RetryPolicy
{
    public const DEFAULT_MAX_RETRIES = 3;
    public const DEFAULT_BASE_DELAY_MS = 500;
    public const DEFAULT_MAX_DELAY_MS = 30_000;
    public const DEFAULT_JITTER_FACTOR = 0.25;

    public function __construct(
        public int $maxRetries = self::DEFAULT_MAX_RETRIES,
        public int $baseDelayMs = self::DEFAULT_BASE_DELAY_MS,
        public int $maxDelayMs = self::DEFAULT_MAX_DELAY_MS,
        public float $jitterFactor = self::DEFAULT_JITTER_FACTOR,
    ) {
        if ($this->maxRetries < 0) {
            throw new ValidationException('maxRetries', 'maxRetries must be non-negative.');
        }
        if ($this->baseDelayMs < 0) {
            throw new ValidationException('baseDelayMs', 'baseDelayMs must be non-negative.');
        }
        if ($this->maxDelayMs < $this->baseDelayMs) {
            throw new ValidationException('maxDelayMs', 'maxDelayMs must be greater than or equal to baseDelayMs.');
        }
        if (!is_finite($this->jitterFactor) || $this->jitterFactor < 0.0 || $this->jitterFactor > 1.0) {
            throw new ValidationException('jitterFactor', 'jitterFactor must be finite and between 0.0 and 1.0.');
        }
    }

    public static function default(): self
    {
        return new self();
    }

    public static function noRetry(): self
    {
        return new self(maxRetries: 0, baseDelayMs: 0, maxDelayMs: 0, jitterFactor: 0.0);
    }
}
