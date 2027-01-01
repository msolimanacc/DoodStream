<?php

declare(strict_types=1);

namespace DoodStream\Sdk\Domain;

final readonly class FileListItem
{
    public function __construct(
        public string $fileCode,
        public string $folderId,
        public string $title,
        public string $downloadUrl,
        public string $singleImg,
        public bool $canPlay,
        public int $length,
        public int $views,
        public string $uploaded,
        public bool $isPublic,
    ) {}
}
