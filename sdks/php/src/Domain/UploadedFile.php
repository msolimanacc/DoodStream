<?php

declare(strict_types=1);

namespace DoodStream\Sdk\Domain;

final readonly class UploadedFile
{
    public function __construct(
        public string $fileCode,
        public string $title,
        public int $status,
        public string $downloadUrl,
        public string $singleImg,
        public string $splashImg,
        public bool $canPlay,
        public int $size,
        public int $length,
        public string $uploaded,
        public string $protectedEmbed,
        public string $protectedDownload,
    ) {}
}
