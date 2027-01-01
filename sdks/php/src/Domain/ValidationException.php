<?php

declare(strict_types=1);

namespace DoodStream\Sdk\Domain;

final class ValidationException extends DoodStreamException
{
    public function __construct(
        public readonly string $field,
        string $message,
    ) {
        parent::__construct($message);
    }

    /** @return array<string, mixed> */
    public function __debugInfo(): array
    {
        return [
            'field' => $this->field,
            'message' => $this->getMessage(),
        ];
    }
}
