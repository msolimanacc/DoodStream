<?php

declare(strict_types=1);

namespace DoodStream\Sdk\Domain;

final readonly class RemoteUploadAdded
{
    public function __construct(
        public string $fileCode,
        public string $newTitle,
        public int $totalSlots,
        public int $usedSlots,
    ) {}
}
