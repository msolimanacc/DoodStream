<?php

declare(strict_types=1);

namespace DoodStream\Sdk\Application;

use DoodStream\Sdk\Domain\ClonedFile;
use DoodStream\Sdk\Domain\HttpTransportInterface;
use DoodStream\Sdk\Domain\UploadedFile;
use DoodStream\Sdk\Domain\ValidationException;
use DoodStream\Sdk\Infrastructure\DoodStreamJson;
use GuzzleHttp\Psr7\Utils;
use Psr\Http\Message\StreamInterface;

final class UploadService
{
    public function __construct(
        private readonly HttpTransportInterface $transport,
        private readonly string $apiKey,
        private readonly int $maxErrorSnippetLength = 256,
    ) {}

    public function getServer(): string
    {
        $response = $this->transport->get('/upload/server', [], true);
        return DoodStreamJson::parseUploadServer($response, $this->apiKey, $this->maxErrorSnippetLength);
    }

    /**
     * Streams a local file to a DoodStream CDN upload node.
     *
     * Accepts:
     * - PSR-7 StreamInterface (replayable on 429 only when isSeekable() is true)
     * - PHP stream resource (replayable on 429 only when stream metadata reports seekable)
     * - callable(): StreamInterface|resource (always replayable on 429; invoked once per attempt)
     *
     * Non-seekable streams are NEVER buffered into RAM and NEVER retried.
     *
     * @param StreamInterface|resource|callable $source
     */
    public function uploadLocalFile(
        string $uploadServerUrl,
        mixed $source,
        string $filename,
        ?string $folderId = null,
        ?string $contentType = null,
    ): UploadedFile {
        $cleanUrl = Validation::validateHttpUrl($uploadServerUrl, 'uploadServerUrl');
        $cleanFilename = Validation::requireNonEmpty($filename, 'filename');

        $fields = ['api_key' => $this->apiKey];
        if ($folderId !== null && trim($folderId) !== '') {
            $fields['fld_id'] = trim($folderId);
        }

        $fileStream = null;
        $replayable = false;
        $streamFactory = null;

        if ($source instanceof StreamInterface) {
            $fileStream = $source;
            if ($source->isSeekable()) {
                $startPosition = $source->tell();
                $replayable = true;
                $streamFactory = static function () use ($source, $startPosition): StreamInterface {
                    $source->seek($startPosition);
                    return $source;
                };
            }
        } elseif (is_resource($source)) {
            if (get_resource_type($source) !== 'stream') {
                throw new ValidationException('source', 'Upload resource must be a valid stream resource.');
            }
            $meta = stream_get_meta_data($source);
            $isSeekable = $meta['seekable'];
            $wrapped = Utils::streamFor($source);
            $fileStream = $wrapped;
            if ($isSeekable) {
                $startPosition = $wrapped->tell();
                $replayable = true;
                $streamFactory = static function () use ($wrapped, $startPosition): StreamInterface {
                    $wrapped->seek($startPosition);
                    return $wrapped;
                };
            }
        } elseif (is_callable($source)) {
            $replayable = true;
            $streamFactory = static function () use ($source): StreamInterface {
                $produced = $source();
                if ($produced instanceof StreamInterface) {
                    return $produced;
                }
                if (is_resource($produced) && get_resource_type($produced) === 'stream') {
                    return Utils::streamFor($produced);
                }
                throw new ValidationException('source', 'Stream factory callable must return a StreamInterface or stream resource.');
            };
        } else {
            throw new ValidationException('source', 'Upload source must be a StreamInterface, stream resource, or callable factory.');
        }

        $response = $this->transport->postMultipart(
            url: $cleanUrl,
            fields: $fields,
            fileFieldName: 'file',
            fileStream: $fileStream,
            filename: $cleanFilename,
            contentType: $contentType,
            replayable: $replayable,
            streamFactory: $streamFactory,
        );

        return DoodStreamJson::parseUploadedFile($response, $this->apiKey, $this->maxErrorSnippetLength);
    }

    /**
     * Chains GET /upload/server and POST {uploadServerUrl}, reusing the same upload server URL on 429 retry.
     *
     * @param StreamInterface|resource|callable $source
     */
    public function uploadFile(
        mixed $source,
        string $filename,
        ?string $folderId = null,
        ?string $contentType = null,
    ): UploadedFile {
        $uploadServerUrl = $this->getServer();
        return $this->uploadLocalFile($uploadServerUrl, $source, $filename, $folderId, $contentType);
    }

    /**
     * Streams a file from disk by path, opening a fresh handle on each 429 retry attempt
     * (reusing the same uploadServerUrl) and closing all opened handles on completion or error.
     */
    public function uploadFileFromPath(
        string $path,
        ?string $folderId = null,
        ?string $filename = null,
        ?string $contentType = null,
    ): UploadedFile {
        $cleanPath = Validation::requireNonEmpty($path, 'path');
        if (!is_file($cleanPath) || !is_readable($cleanPath)) {
            throw new ValidationException('path', "File does not exist or is not readable: {$cleanPath}");
        }

        $resolvedFilename = $filename !== null ? Validation::requireNonEmpty($filename, 'filename') : basename($cleanPath);
        $uploadServerUrl = $this->getServer();

        /** @var list<resource> $openedHandles */
        $openedHandles = [];
        try {
            return $this->uploadLocalFile(
                uploadServerUrl: $uploadServerUrl,
                source: static function () use ($cleanPath, &$openedHandles) {
                    $handle = fopen($cleanPath, 'rb');
                    if ($handle === false) {
                        throw new ValidationException('path', "Unable to open file for reading: {$cleanPath}");
                    }
                    $openedHandles[] = $handle;
                    return $handle;
                },
                filename: $resolvedFilename,
                folderId: $folderId,
                contentType: $contentType,
            );
        } finally {
            foreach ($openedHandles as $handle) {
                if (is_resource($handle)) {
                    fclose($handle);
                }
            }
        }
    }

    public function cloneFile(string $fileCode, ?string $folderId = null): ClonedFile
    {
        $query = [
            'file_code' => Validation::requireNonEmpty($fileCode, 'file_code'),
        ];
        if ($folderId !== null && trim($folderId) !== '') {
            $query['fld_id'] = trim($folderId);
        }

        $response = $this->transport->get('/file/clone', $query, false);
        return DoodStreamJson::parseClonedFile($response, $this->apiKey, $this->maxErrorSnippetLength);
    }
}
