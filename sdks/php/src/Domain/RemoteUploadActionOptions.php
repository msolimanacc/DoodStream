<?php

declare(strict_types=1);

namespace DoodStream\Sdk\Domain;

final readonly class RemoteUploadActionOptions
{
    public function __construct(
        public bool $restartErrors = false,
        public bool $clearErrors = false,
        public bool $clearAll = false,
        public ?string $deleteCode = null,
    ) {}
}
