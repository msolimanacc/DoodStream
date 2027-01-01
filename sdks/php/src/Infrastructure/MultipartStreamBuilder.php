<?php

declare(strict_types=1);

namespace DoodStream\Sdk\Infrastructure;

use GuzzleHttp\Psr7\AppendStream;
use Psr\Http\Message\StreamFactoryInterface;
use Psr\Http\Message\StreamInterface;

final class MultipartStreamBuilder
{
    private function __construct() {}

    /**
     * Escapes backslash BEFORE double quote and strips CR/LF and ASCII control characters.
     */
    public static function escapeFilename(string $filename): string
    {
        $clean = preg_replace('/[\x00-\x1F\x7F]+/', '', $filename) ?? '';
        return str_replace(['\\', '"'], ['\\\\', '\\"'], $clean);
    }

    /**
     * Strips ASCII control characters (including CR and LF) from header values such as Content-Type.
     */
    public static function sanitizeHeaderValue(string $value): string
    {
        return preg_replace('/[\x00-\x1F\x7F]+/', '', $value) ?? '';
    }

    /**
     * Strips CR and LF from multipart form field names/values to prevent header/body smuggling.
     */
    public static function sanitizeFormValue(string $value): string
    {
        return str_replace(["\r", "\n"], '', $value);
    }

    /**
     * Builds a streaming multipart/form-data body without buffering the file stream into RAM.
     *
     * @param array<string, string> $fields
     * @return array{boundary: string, stream: StreamInterface}
     */
    public static function build(
        array $fields,
        string $fileFieldName,
        StreamInterface $fileStream,
        string $filename,
        ?string $contentType,
        StreamFactoryInterface $streamFactory,
        ?string $boundary = null,
    ): array {
        $resolvedBoundary = $boundary ?? ('----DoodStreamBoundary' . bin2hex(random_bytes(16)));
        $append = new AppendStream();

        foreach ($fields as $name => $value) {
            $safeName = self::escapeFilename($name);
            $safeValue = self::sanitizeFormValue($value);
            $partHeader = "--{$resolvedBoundary}\r\n"
                . "Content-Disposition: form-data; name=\"{$safeName}\"\r\n\r\n"
                . "{$safeValue}\r\n";
            $append->addStream($streamFactory->createStream($partHeader));
        }

        $safeFileField = self::escapeFilename($fileFieldName);
        $safeFilename = self::escapeFilename($filename);
        $resolvedType = $contentType !== null ? self::sanitizeHeaderValue($contentType) : 'application/octet-stream';
        if ($resolvedType === '') {
            $resolvedType = 'application/octet-stream';
        }

        $fileHeader = "--{$resolvedBoundary}\r\n"
            . "Content-Disposition: form-data; name=\"{$safeFileField}\"; filename=\"{$safeFilename}\"\r\n"
            . "Content-Type: {$resolvedType}\r\n\r\n";

        $append->addStream($streamFactory->createStream($fileHeader));
        $append->addStream($fileStream);
        $append->addStream($streamFactory->createStream("\r\n--{$resolvedBoundary}--\r\n"));

        return [
            'boundary' => $resolvedBoundary,
            'stream' => $append,
        ];
    }
}
