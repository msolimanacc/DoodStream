<?php

declare(strict_types=1);

namespace DoodStream\Sdk\Domain;

final readonly class RemoteUploadSlots
{
    public function __construct(
        public int $totalSlots,
        public int $usedSlots,
    ) {}
}
