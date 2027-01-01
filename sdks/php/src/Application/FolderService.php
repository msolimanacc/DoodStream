<?php

declare(strict_types=1);

namespace DoodStream\Sdk\Application;

use DoodStream\Sdk\Domain\FolderCreated;
use DoodStream\Sdk\Domain\FolderListResult;
use DoodStream\Sdk\Domain\HttpTransportInterface;
use DoodStream\Sdk\Infrastructure\DoodStreamJson;

final class FolderService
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

    public function create(string $name, ?string $parentId = null): FolderCreated
    {
        $query = [
            'name' => Validation::requireNonEmpty($name, 'name'),
        ];
        if ($parentId !== null && trim($parentId) !== '') {
            $query['parent_id'] = trim($parentId);
        }

        $response = $this->transport->get('/folder/create', $query, false);
        return DoodStreamJson::parseFolderCreated($response, $this->apiKey, $this->maxErrorSnippetLength);
    }

    public function rename(string $folderId, string $name): bool
    {
        $query = [
            'fld_id' => Validation::requireNonEmpty($folderId, 'fld_id'),
            'name' => Validation::requireNonEmpty($name, 'name'),
        ];

        $response = $this->transport->get('/folder/rename', $query, false);
        return DoodStreamJson::parseBoolResult($response, $this->apiKey, $this->maxErrorSnippetLength);
    }

    public function list(string $folderId = '0', ?bool $onlyFolders = null): FolderListResult
    {
        $query = [
            'fld_id' => Validation::requireNonEmpty($folderId, 'fld_id'),
        ];
        if ($onlyFolders !== null) {
            $query['only_folders'] = $onlyFolders ? '1' : '0';
        }

        $response = $this->transport->get('/folder/list', $query, true);
        return DoodStreamJson::parseFolderList($response, $this->apiKey, $this->maxErrorSnippetLength);
    }
}
