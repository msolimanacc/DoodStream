<?php

declare(strict_types=1);

namespace DoodStream\Sdk\Application;

use DoodStream\Sdk\Domain\AddRemoteUploadOptions;
use DoodStream\Sdk\Domain\HttpTransportInterface;
use DoodStream\Sdk\Domain\RemoteUploadActionOptions;
use DoodStream\Sdk\Domain\RemoteUploadActionResult;
use DoodStream\Sdk\Domain\RemoteUploadAdded;
use DoodStream\Sdk\Domain\RemoteUploadItem;
use DoodStream\Sdk\Domain\RemoteUploadSlots;
use DoodStream\Sdk\Domain\ValidationException;
use DoodStream\Sdk\Infrastructure\DoodStreamJson;

final class RemoteUploadService
{
    public function __construct(
        private readonly HttpTransportInterface $transport,
        #[\SensitiveParameter]
        private readonly string $apiKey,
        private readonly int $maxErrorSnippetLength = 256,
    ) {}

    /** @return array<string, mixed> */
    public function __debugInfo(): array
    {
        return [
            'transport' => $this->transport,
            'apiKey' => '[REDACTED]',
            'maxErrorSnippetLength' => $this->maxErrorSnippetLength,
        ];
    }

    public function add(string $remoteUrl, ?AddRemoteUploadOptions $options = null): RemoteUploadAdded
    {
        $query = [
            'url' => Validation::validateHttpUrl($remoteUrl, 'url'),
        ];
        if ($options !== null) {
            if ($options->folderId !== null && trim($options->folderId) !== '') {
                $query['fld_id'] = trim($options->folderId);
            }
            if ($options->newTitle !== null && trim($options->newTitle) !== '') {
                $query['new_title'] = trim($options->newTitle);
            }
        }

        $response = $this->transport->get('/upload/url', $query, false);
        return DoodStreamJson::parseRemoteUploadAdded($response, $this->apiKey, $this->maxErrorSnippetLength);
    }

    /**
     * @return list<RemoteUploadItem>
     */
    public function list(): array
    {
        $response = $this->transport->get('/urlupload/list', [], true);
        return DoodStreamJson::parseRemoteUploadItems($response, $this->apiKey, $this->maxErrorSnippetLength);
    }

    /**
     * @return list<RemoteUploadItem>
     */
    public function getStatus(string $fileCode): array
    {
        $query = ['file_code' => Validation::requireNonEmpty($fileCode, 'file_code')];
        $response = $this->transport->get('/urlupload/status', $query, true);
        return DoodStreamJson::parseRemoteUploadItems($response, $this->apiKey, $this->maxErrorSnippetLength);
    }

    public function getSlots(): RemoteUploadSlots
    {
        $response = $this->transport->get('/urlupload/slots', [], true);
        return DoodStreamJson::parseRemoteUploadSlots($response, $this->apiKey, $this->maxErrorSnippetLength);
    }

    public function performActions(RemoteUploadActionOptions $options): RemoteUploadActionResult
    {
        $query = [];
        if ($options->restartErrors) {
            $query['restart_errors'] = '1';
        }
        if ($options->clearErrors) {
            $query['clear_errors'] = '1';
        }
        if ($options->clearAll) {
            $query['clear_all'] = '1';
        }
        if ($options->deleteCode !== null && trim($options->deleteCode) !== '') {
            $query['delete_code'] = trim($options->deleteCode);
        }
        if ($query === []) {
            throw new ValidationException('actions', 'At least one remote upload action must be specified.');
        }

        $response = $this->transport->get('/urlupload/actions', $query, false);
        return DoodStreamJson::parseRemoteUploadActionResult($response, $this->apiKey, $this->maxErrorSnippetLength);
    }

    public function restartErrors(): RemoteUploadActionResult
    {
        return $this->performActions(new RemoteUploadActionOptions(restartErrors: true));
    }

    public function clearErrors(): RemoteUploadActionResult
    {
        return $this->performActions(new RemoteUploadActionOptions(clearErrors: true));
    }

    public function clearAll(): RemoteUploadActionResult
    {
        return $this->performActions(new RemoteUploadActionOptions(clearAll: true));
    }

    public function deleteTransfer(string $fileCode): RemoteUploadActionResult
    {
        return $this->performActions(new RemoteUploadActionOptions(
            deleteCode: Validation::requireNonEmpty($fileCode, 'file_code'),
        ));
    }
}
