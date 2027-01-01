<?php

declare(strict_types=1);

namespace DoodStream\Sdk\Domain;

final readonly class RemoteUploadItem
{
    public function __construct(
        public string $fileCode,
        public string $folderId,
        public string $remoteUrl,
        public string $status,
        public int $bytesTotal,
        public int $bytesDownloaded,
        public string $created,
    ) {}
}
