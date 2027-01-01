<?php

declare(strict_types=1);

namespace DoodStream\Sdk\Domain;

final readonly class HttpResponse
{
    /**
     * @param array<string, list<string>> $headers
     */
    public function __construct(
        public int $statusCode,
        public string $body,
        public array $headers = [],
    ) {}

    public function getHeaderLine(string $name): ?string
    {
        $needle = strtolower($name);
        foreach ($this->headers as $headerName => $values) {
            if (strtolower($headerName) === $needle) {
                $joined = trim(implode(', ', $values));
                return $joined !== '' ? $joined : null;
            }
        }
        return null;
    }
}
