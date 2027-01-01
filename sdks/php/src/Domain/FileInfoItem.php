<?php

declare(strict_types=1);

namespace DoodStream\Sdk\Domain;

final readonly class FileInfoItem
{
    public function __construct(
        public string $fileCode,
        public int $status,
        public string $title,
        public string $singleImg,
        public string $splashImg,
        public bool $canPlay,
        public int $size,
        public int $views,
        public int $length,
        public string $uploaded,
        public ?string $lastView,
        public string $protectedEmbed,
        public string $protectedDownload,
    ) {}
}
