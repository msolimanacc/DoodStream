<?php

declare(strict_types=1);

namespace DoodStream\Sdk\Domain;

class ApiException extends DoodStreamException
{
    public function __construct(
        string $message,
        public readonly int $httpStatus,
        public readonly ?int $apiStatus = null,
        public readonly ?string $apiMessage = null,
        public readonly ?string $serverTime = null,
        public readonly ?string $responseSnippet = null,
    ) {
        parent::__construct($message, $apiStatus ?? $httpStatus);
    }

    /** @return array<string, mixed> */
    public function __debugInfo(): array
    {
        return [
            'message' => $this->getMessage(),
            'httpStatus' => $this->httpStatus,
            'apiStatus' => $this->apiStatus,
            'apiMessage' => $this->apiMessage,
            'serverTime' => $this->serverTime,
            'responseSnippet' => $this->responseSnippet,
        ];
    }

    public function __toString(): string
    {
        $status = $this->apiStatus !== null ? "http={$this->httpStatus}, api={$this->apiStatus}" : "http={$this->httpStatus}";
        return sprintf('%s (%s): %s', static::class, $status, $this->getMessage());
    }
}
