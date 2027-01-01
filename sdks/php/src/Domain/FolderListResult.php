<?php

declare(strict_types=1);

namespace DoodStream\Sdk\Domain;

final readonly class FolderListResult
{
    /**
     * @param list<FolderItem> $folders
     * @param list<FileListItem> $files
     */
    public function __construct(
        public array $folders,
        public array $files,
    ) {}
}
