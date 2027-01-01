<?php

declare(strict_types=1);

namespace DoodStream\Sdk\Infrastructure;

use DoodStream\Sdk\Domain\SleeperInterface;

final class SystemSleeper implements SleeperInterface
{
    public function sleepMs(int $milliseconds): void
    {
        if ($milliseconds <= 0) {
            return;
        }
        usleep($milliseconds * 1000);
    }
}
