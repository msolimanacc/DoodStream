<?php

declare(strict_types=1);

namespace DoodStream\Sdk\Domain;

final readonly class FolderCreated
{
    public function __construct(
        public string $folderId,
    ) {}
}
