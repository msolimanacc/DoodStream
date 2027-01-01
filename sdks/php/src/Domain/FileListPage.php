<?php

declare(strict_types=1);

namespace DoodStream\Sdk\Domain;

final readonly class FileListPage
{
    /**
     * @param list<FileListItem> $files
     */
    public function __construct(
        public int $totalPages,
        public int $resultsTotal,
        public int $results,
        public array $files,
    ) {}
}
