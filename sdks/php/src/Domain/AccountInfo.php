<?php

declare(strict_types=1);

namespace DoodStream\Sdk\Domain;

final readonly class AccountInfo
{
    public function __construct(
        public string $email,
        public string $balance,
        public int $storageUsed,
        public ?int $storageLeft,
        public bool $isStorageUnlimited,
        public ?string $premiumExpire,
    ) {}
}
