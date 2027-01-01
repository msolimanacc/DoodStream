<?php

declare(strict_types=1);

namespace DoodStream\Sdk\Domain;

final readonly class EmbedUrlOptions
{
    /**
     * @param list<SubtitleTrack>|null $subtitles
     */
    public function __construct(
        public ?string $posterUrl = null,
        public ?array $subtitles = null,
        public ?string $subtitleJsonUrl = null,
    ) {}
}
