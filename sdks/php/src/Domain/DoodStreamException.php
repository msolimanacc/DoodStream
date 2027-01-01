<?php

declare(strict_types=1);

namespace DoodStream\Sdk\Domain;

class DoodStreamException extends \RuntimeException
{
    public function __construct(string $message, int $code = 0)
    {
        // Always pass null as $previous so raw unredacted transport exceptions never leak.
        parent::__construct($message, $code, null);
    }

    /** @return array<string, mixed> */
    public function __debugInfo(): array
    {
        return [
            'message' => $this->getMessage(),
            'code' => $this->getCode(),
        ];
    }

    public function __toString(): string
    {
        return static::class . ': ' . $this->getMessage();
    }
}
