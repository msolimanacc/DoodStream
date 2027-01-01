<?php

declare(strict_types=1);

namespace DoodStream\Sdk;

use DoodStream\Sdk\Application\AccountService;
use DoodStream\Sdk\Application\ExtrasService;
use DoodStream\Sdk\Application\FileService;
use DoodStream\Sdk\Application\FolderService;
use DoodStream\Sdk\Application\RemoteUploadService;
use DoodStream\Sdk\Application\UploadService;
use DoodStream\Sdk\Domain\DoodStreamConfig;
use DoodStream\Sdk\Domain\HttpTransportInterface;
use DoodStream\Sdk\Domain\SleeperInterface;
use DoodStream\Sdk\Infrastructure\Psr18HttpTransport;
use DoodStream\Sdk\Infrastructure\RetryingHttpTransport;
use DoodStream\Sdk\Infrastructure\SystemSleeper;
use Psr\Http\Client\ClientInterface;
use Psr\Http\Message\RequestFactoryInterface;
use Psr\Http\Message\StreamFactoryInterface;

final class DoodStreamClient implements \Stringable
{
    private readonly DoodStreamConfig $config;
    private readonly AccountService $accountService;
    private readonly UploadService $uploadService;
    private readonly RemoteUploadService $remoteUploadService;
    private readonly FolderService $folderService;
    private readonly FileService $fileService;
    private readonly ExtrasService $extrasService;

    public function __construct(
        DoodStreamConfig $config,
        ?ClientInterface $httpClient = null,
        ?RequestFactoryInterface $requestFactory = null,
        ?StreamFactoryInterface $streamFactory = null,
        ?SleeperInterface $sleeper = null,
        ?ClientInterface $uploadHttpClient = null,
        ?HttpTransportInterface $transport = null,
    ) {
        $this->config = $config;

        if ($transport !== null) {
            $resolvedTransport = $transport;
        } else {
            $inner = new Psr18HttpTransport(
                config: $config,
                httpClient: $httpClient,
                requestFactory: $requestFactory,
                streamFactory: $streamFactory,
                uploadHttpClient: $uploadHttpClient,
            );
            $resolvedTransport = new RetryingHttpTransport(
                inner: $inner,
                policy: $config->retryPolicy,
                sleeper: $sleeper ?? new SystemSleeper(),
                rateLimiter: $config->rateLimiter,
                apiKey: $config->apiKey,
            );
        }

        $maxSnippet = $config->maxErrorSnippetLength;
        $this->accountService = new AccountService($resolvedTransport, $config->apiKey, $maxSnippet);
        $this->uploadService = new UploadService($resolvedTransport, $config->apiKey, $maxSnippet);
        $this->remoteUploadService = new RemoteUploadService($resolvedTransport, $config->apiKey, $maxSnippet);
        $this->folderService = new FolderService($resolvedTransport, $config->apiKey, $maxSnippet);
        $this->fileService = new FileService($resolvedTransport, $config->apiKey, $maxSnippet);
        $this->extrasService = new ExtrasService($config->embedBaseUrl);
    }

    public function config(): DoodStreamConfig
    {
        return $this->config;
    }

    public function account(): AccountService
    {
        return $this->accountService;
    }

    public function upload(): UploadService
    {
        return $this->uploadService;
    }

    public function remoteUpload(): RemoteUploadService
    {
        return $this->remoteUploadService;
    }

    public function folders(): FolderService
    {
        return $this->folderService;
    }

    public function files(): FileService
    {
        return $this->fileService;
    }

    public function extras(): ExtrasService
    {
        return $this->extrasService;
    }

    /** @return array<string, mixed> */
    public function __debugInfo(): array
    {
        return [
            'config' => $this->config->__debugInfo(),
        ];
    }

    public function __toString(): string
    {
        return 'DoodStreamClient(' . $this->config . ')';
    }
}
