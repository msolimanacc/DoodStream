<?php

declare(strict_types=1);

namespace DoodStream\Sdk\Domain;

final readonly class RemoteUploadActionResult
{
    public function __construct(
        public string $msg,
        public int $status,
        public ?string $serverTime,
    ) {}
}
