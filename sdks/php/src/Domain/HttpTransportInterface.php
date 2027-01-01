<?php

declare(strict_types=1);

namespace DoodStream\Sdk\Domain;

interface HttpTransportInterface
{
    /**
     * @param array<string, string> $query
     */
    public function get(string $path, array $query, bool $idempotent): HttpResponse;

    /**
     * @param array<string, string> $fields
     * @param (\Psr\Http\Message\StreamInterface|resource|null) $fileStream
     * @param (callable(): (\Psr\Http\Message\StreamInterface|resource))|null $streamFactory
     */
    public function postMultipart(
        string $url,
        array $fields,
        string $fileFieldName,
        mixed $fileStream,
        string $filename,
        ?string $contentType = null,
        bool $replayable = false,
        ?callable $streamFactory = null,
    ): HttpResponse;
}
