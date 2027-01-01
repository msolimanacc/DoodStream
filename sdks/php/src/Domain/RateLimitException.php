<?php

declare(strict_types=1);

namespace DoodStream\Sdk\Domain;

final class RateLimitException extends ApiException
{
    public function __construct(
        string $message,
        int $httpStatus,
        ?int $apiStatus = null,
        ?string $apiMessage = null,
        ?string $serverTime = null,
        ?string $responseSnippet = null,
        public readonly ?int $retryAfterSeconds = null,
    ) {
        parent::__construct($message, $httpStatus, $apiStatus, $apiMessage, $serverTime, $responseSnippet);
    }

    /** @return array<string, mixed> */
    public function __debugInfo(): array
    {
        return [
            ...parent::__debugInfo(),
            'retryAfterSeconds' => $this->retryAfterSeconds,
        ];
    }
}
