<?php

declare(strict_types=1);

namespace DoodStream\Sdk\Infrastructure;

use DoodStream\Sdk\Domain\DoodStreamConfig;
use DoodStream\Sdk\Domain\HttpResponse;
use DoodStream\Sdk\Domain\HttpTransportInterface;
use DoodStream\Sdk\Domain\TransportException;
use GuzzleHttp\Client;
use GuzzleHttp\Psr7\HttpFactory;
use GuzzleHttp\Psr7\Utils;
use Psr\Http\Client\ClientInterface;
use Psr\Http\Message\RequestFactoryInterface;
use Psr\Http\Message\ResponseInterface;
use Psr\Http\Message\StreamFactoryInterface;
use Psr\Http\Message\StreamInterface;

final class Psr18HttpTransport implements HttpTransportInterface
{
    private readonly ClientInterface $httpClient;
    private readonly ClientInterface $uploadHttpClient;
    private readonly RequestFactoryInterface $requestFactory;
    private readonly StreamFactoryInterface $streamFactory;

    public function __construct(
        private readonly DoodStreamConfig $config,
        ?ClientInterface $httpClient = null,
        ?RequestFactoryInterface $requestFactory = null,
        ?StreamFactoryInterface $streamFactory = null,
        ?ClientInterface $uploadHttpClient = null,
    ) {
        $this->httpClient = $httpClient ?? new Client([
            'http_errors' => false,
            'allow_redirects' => false,
            'timeout' => $config->timeoutSeconds,
            'connect_timeout' => $config->timeoutSeconds,
        ]);

        // Disable automatic redirect-following on non-replayable POST uploads so
        // 307/308 responses cannot attempt to resend a consumed stream.
        $this->uploadHttpClient = $uploadHttpClient ?? $httpClient ?? new Client([
            'http_errors' => false,
            'allow_redirects' => false,
            'timeout' => $config->uploadTimeoutSeconds,
            'connect_timeout' => $config->timeoutSeconds,
        ]);

        $defaultFactory = new HttpFactory();
        $this->requestFactory = $requestFactory ?? $defaultFactory;
        $this->streamFactory = $streamFactory ?? $defaultFactory;
    }

    /**
     * @param array<string, string> $query
     */
    public function get(string $path, array $query, bool $idempotent): HttpResponse
    {
        $params = ['key' => $this->config->apiKey, ...$query];
        $queryString = http_build_query($params, '', '&', PHP_QUERY_RFC3986);
        $url = $this->config->baseUrl . '/' . ltrim($path, '/') . '?' . $queryString;

        $request = $this->requestFactory->createRequest('GET', $url)
            ->withHeader('Accept', 'application/json');

        try {
            $response = $this->httpClient->sendRequest($request);
        } catch (\Throwable $e) {
            throw new TransportException(
                ApiKeyRedactor::redact($e->getMessage(), $this->config->apiKey),
            );
        }

        return self::toHttpResponse($response);
    }

    /**
     * @param array<string, string> $fields
     * @param StreamInterface|resource|null $fileStream
     * @param (callable(): (StreamInterface|resource))|null $streamFactory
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
    ): HttpResponse {
        $resolvedStream = $this->resolveStream($fileStream, $streamFactory);
        $uploadUrl = $this->appendBareApiKey($url, $this->config->apiKey);

        $built = MultipartStreamBuilder::build(
            fields: $fields,
            fileFieldName: $fileFieldName,
            fileStream: $resolvedStream,
            filename: $filename,
            contentType: $contentType,
            streamFactory: $this->streamFactory,
        );

        $request = $this->requestFactory->createRequest('POST', $uploadUrl)
            ->withHeader('Accept', 'application/json')
            ->withHeader('Content-Type', 'multipart/form-data; boundary=' . $built['boundary'])
            ->withBody($built['stream']);

        try {
            $response = $this->uploadHttpClient->sendRequest($request);
        } catch (\Throwable $e) {
            throw new TransportException(
                ApiKeyRedactor::redact($e->getMessage(), $this->config->apiKey),
            );
        }

        return self::toHttpResponse($response);
    }

    /**
     * @param StreamInterface|resource|null $fileStream
     * @param (callable(): (StreamInterface|resource))|null $streamFactory
     */
    private function resolveStream(mixed $fileStream, ?callable $streamFactory): StreamInterface
    {
        $source = $fileStream ?? ($streamFactory !== null ? $streamFactory() : null);
        if ($source instanceof StreamInterface) {
            return $source;
        }
        if (is_resource($source)) {
            return Utils::streamFor($source);
        }
        throw new \InvalidArgumentException('Upload source must be a StreamInterface or stream resource.');
    }

    private function appendBareApiKey(string $uploadServerUrl, string $apiKey): string
    {
        $encodedKey = rawurlencode($apiKey);
        if (str_contains($uploadServerUrl, '?')) {
            if (str_ends_with($uploadServerUrl, '?') || str_ends_with($uploadServerUrl, '&')) {
                return $uploadServerUrl . $encodedKey;
            }
            return $uploadServerUrl . '&' . $encodedKey;
        }
        return $uploadServerUrl . '?' . $encodedKey;
    }

    private static function toHttpResponse(ResponseInterface $response): HttpResponse
    {
        /** @var array<string, list<string>> $headers */
        $headers = [];
        foreach ($response->getHeaders() as $name => $values) {
            $headers[$name] = array_values(array_map('strval', $values));
        }

        return new HttpResponse(
            statusCode: $response->getStatusCode(),
            body: (string) $response->getBody(),
            headers: $headers,
        );
    }
}
