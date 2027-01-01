<?php

declare(strict_types=1);

namespace DoodStream\Sdk\Domain;

final readonly class FileStatusItem
{
    public function __construct(
        public string $fileCode,
        public string $status,
    ) {}
}
