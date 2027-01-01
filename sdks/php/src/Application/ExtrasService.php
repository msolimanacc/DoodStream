<?php

declare(strict_types=1);

namespace DoodStream\Sdk\Application;

use DoodStream\Sdk\Domain\DoodStreamConfig;
use DoodStream\Sdk\Domain\EmbedUrlOptions;
use DoodStream\Sdk\Domain\SubtitleTrack;
use DoodStream\Sdk\Domain\ValidationException;

/**
 * Pure, zero-network URL builders for DoodStream embed extras (posters and remote subtitles).
 */
final class ExtrasService
{
    private readonly string $embedBaseUrl;

    public function __construct(string $embedBaseUrl = DoodStreamConfig::DEFAULT_EMBED_BASE_URL)
    {
        $this->embedBaseUrl = rtrim(Validation::validateHttpUrl($embedBaseUrl, 'embedBaseUrl'), '/');
    }

    public function extractFileCode(string $fileCodeOrEmbedPath): string
    {
        $normalized = Validation::requireNonEmpty($fileCodeOrEmbedPath, 'fileCodeOrEmbedPath');
        $lower = strtolower($normalized);

        if (str_starts_with($lower, 'http://') || str_starts_with($lower, 'https://') || str_starts_with($normalized, '//')) {
            $toParse = str_starts_with($normalized, '//') ? ('https:' . $normalized) : $normalized;
            $parts = parse_url($toParse);
            if (!is_array($parts) || !isset($parts['host']) || $parts['host'] === '') {
                throw new ValidationException('fileCodeOrEmbedPath', 'Invalid embed URL.');
            }
            if (isset($parts['query']) || isset($parts['fragment'])) {
                throw new ValidationException('fileCodeOrEmbedPath', 'Embed URL must not include a query string or fragment.');
            }
            $path = $parts['path'] ?? '';
            if (!str_starts_with($path, '/e/')) {
                throw new ValidationException('fileCodeOrEmbedPath', 'Embed URL path must start with /e/.');
            }
            $normalized = substr($path, 3);
        } elseif (str_starts_with($normalized, '/e/')) {
            $normalized = substr($normalized, 3);
        } elseif (str_starts_with($normalized, '/')) {
            throw new ValidationException('fileCodeOrEmbedPath', 'Relative embed path must start with /e/.');
        }

        if (
            $normalized === ''
            || str_contains($normalized, '/')
            || str_contains($normalized, '?')
            || str_contains($normalized, '#')
        ) {
            throw new ValidationException(
                'fileCodeOrEmbedPath',
                'Could not extract a valid file code without extra path segments.',
            );
        }

        if (preg_match('/\s/', $normalized) === 1) {
            throw new ValidationException('fileCodeOrEmbedPath', 'File code must not contain whitespace.');
        }

        return $normalized;
    }

    public function buildRemoteSplashUrl(string $fileCodeOrEmbedPath, string $posterUrl): string
    {
        $code = $this->extractFileCode($fileCodeOrEmbedPath);
        $cleanPoster = Validation::validateHttpUrl($posterUrl, 'posterUrl');
        return $this->embedBaseUrl . '/e/' . rawurlencode($code) . '?c_poster=' . rawurlencode($cleanPoster);
    }

    /**
     * @param list<SubtitleTrack> $subtitles
     */
    public function buildRemoteSubtitlesUrl(string $fileCodeOrEmbedPath, array $subtitles): string
    {
        $code = $this->extractFileCode($fileCodeOrEmbedPath);
        if ($subtitles === []) {
            throw new ValidationException('subtitles', 'At least one subtitle track is required.');
        }
        $params = $this->buildSubtitleParams($subtitles);
        return $this->embedBaseUrl . '/e/' . rawurlencode($code) . '?' . implode('&', $params);
    }

    public function buildRemoteSubtitleJsonUrl(string $fileCodeOrEmbedPath, string $subtitleJsonUrl): string
    {
        $code = $this->extractFileCode($fileCodeOrEmbedPath);
        $cleanJson = Validation::validateHttpUrl($subtitleJsonUrl, 'subtitleJsonUrl');
        return $this->embedBaseUrl . '/e/' . rawurlencode($code) . '?subtitle_json=' . rawurlencode($cleanJson);
    }

    public function buildEmbedUrl(string $fileCodeOrEmbedPath, EmbedUrlOptions $options): string
    {
        $code = $this->extractFileCode($fileCodeOrEmbedPath);
        $hasSubs = $options->subtitles !== null && $options->subtitles !== [];
        $hasJson = $options->subtitleJsonUrl !== null && trim($options->subtitleJsonUrl) !== '';

        if ($hasSubs && $hasJson) {
            throw new ValidationException(
                'options',
                'subtitles and subtitleJsonUrl cannot both be specified at the same time.',
            );
        }

        $params = [];
        if ($options->posterUrl !== null && trim($options->posterUrl) !== '') {
            $cleanPoster = Validation::validateHttpUrl($options->posterUrl, 'posterUrl');
            $params[] = 'c_poster=' . rawurlencode($cleanPoster);
        }
        if ($hasSubs) {
            foreach ($this->buildSubtitleParams($options->subtitles) as $param) {
                $params[] = $param;
            }
        } elseif ($hasJson) {
            $cleanJson = Validation::validateHttpUrl($options->subtitleJsonUrl, 'subtitleJsonUrl');
            $params[] = 'subtitle_json=' . rawurlencode($cleanJson);
        }

        $base = $this->embedBaseUrl . '/e/' . rawurlencode($code);
        return $params === [] ? $base : ($base . '?' . implode('&', $params));
    }

    /**
     * @param list<SubtitleTrack> $subtitles
     * @return list<string>
     */
    private function buildSubtitleParams(array $subtitles): array
    {
        $params = [];
        foreach (array_values($subtitles) as $i => $track) {
            if (!$track instanceof SubtitleTrack) {
                throw new ValidationException("subtitles[{$i}]", 'Subtitle track must be a SubtitleTrack instance.');
            }
            $idx = $i + 1;
            $cleanUrl = Validation::validateHttpUrl($track->fileUrl, "subtitles[{$i}].fileUrl");
            $cleanLabel = Validation::requireNonEmpty($track->label, "subtitles[{$i}].label");
            $params[] = "c{$idx}_file=" . rawurlencode($cleanUrl);
            $params[] = "c{$idx}_label=" . rawurlencode($cleanLabel);
        }
        return $params;
    }
}
