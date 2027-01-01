<?php

declare(strict_types=1);

namespace DoodStream\Sdk\Domain;

interface SleeperInterface
{
    public function sleepMs(int $milliseconds): void;
}
