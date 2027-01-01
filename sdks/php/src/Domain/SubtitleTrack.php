<?php

declare(strict_types=1);

namespace DoodStream\Sdk\Domain;

final readonly class SubtitleTrack
{
    public function __construct(
        public string $fileUrl,
        public string $label,
    ) {}
}
