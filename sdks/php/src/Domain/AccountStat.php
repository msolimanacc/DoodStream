<?php

declare(strict_types=1);

namespace DoodStream\Sdk\Domain;

final readonly class AccountStat
{
    public function __construct(
        public string $day,
        public int $downloads,
        public int $views,
        public string $profitViews,
        public string $profitTotal,
    ) {}
}
