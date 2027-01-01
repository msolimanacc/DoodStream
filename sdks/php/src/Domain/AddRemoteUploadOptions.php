<?php

declare(strict_types=1);

namespace DoodStream\Sdk\Domain;

final readonly class AddRemoteUploadOptions
{
    public function __construct(
        public ?string $folderId = null,
        public ?string $newTitle = null,
    ) {}
}
