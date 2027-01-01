<?php

declare(strict_types=1);

namespace DoodStream\Sdk\Domain;

final readonly class DmcaItem
{
    public function __construct(
        public string $fileCode,
        public string $folderId,
        public string $reportedOn,
        public ?string $disabledOn,
        public string $protectedDownload,
        public string $protectedEmbed,
    ) {}
}
