<?php

declare(strict_types=1);

namespace DoodStream\Sdk\Domain;

final readonly class FolderItem
{
    public function __construct(
        public string $folderId,
        public string $name,
        public string $code,
    ) {}
}
