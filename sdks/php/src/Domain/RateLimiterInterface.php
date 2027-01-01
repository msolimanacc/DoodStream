<?php

declare(strict_types=1);

namespace DoodStream\Sdk\Domain;

interface RateLimiterInterface
{
    public function acquire(): void;
}
