<?php

declare(strict_types=1);

namespace DoodStream\Sdk\Domain;

final readonly class FileImageItem
{
    public function __construct(
        public string $fileCode,
        public int $status,
        public string $title,
        public string $singleImg,
        public string $thumbImg,
        public string $splashImg,
    ) {}
}
