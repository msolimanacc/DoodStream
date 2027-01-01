<?php

declare(strict_types=1);

namespace DoodStream\Sdk\Domain;

final readonly class ClonedFile
{
    public function __construct(
        public string $fileCode,
        public string $embedUrl,
        public string $downloadUrl,
        public string $protectedEmbed,
        public string $protectedDownload,
    ) {}
}
