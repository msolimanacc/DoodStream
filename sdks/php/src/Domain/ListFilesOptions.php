<?php

declare(strict_types=1);

namespace DoodStream\Sdk\Domain;

final readonly class ListFilesOptions
{
    public function __construct(
        public ?int $page = null,
        public ?int $perPage = null,
        public ?string $folderId = null,
        public ?string $created = null,
    ) {}
}
