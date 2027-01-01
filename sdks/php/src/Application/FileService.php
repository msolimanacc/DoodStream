<?php

declare(strict_types=1);

namespace DoodStream\Sdk\Application;

use DoodStream\Sdk\Domain\FileImageItem;
use DoodStream\Sdk\Domain\FileInfoItem;
use DoodStream\Sdk\Domain\FileListItem;
use DoodStream\Sdk\Domain\FileListPage;
use DoodStream\Sdk\Domain\FileStatusItem;
use DoodStream\Sdk\Domain\HttpTransportInterface;
use DoodStream\Sdk\Domain\ListFilesOptions;
use DoodStream\Sdk\Infrastructure\DoodStreamJson;

final class FileService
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

    public function list(?ListFilesOptions $options = null): FileListPage
    {
        $query = [];
        if ($options !== null) {
            if ($options->page !== null) {
                Validation::requirePositive($options->page, 'page');
                $query['page'] = (string) $options->page;
            }
            if ($options->perPage !== null) {
                Validation::requireRange($options->perPage, 1, 200, 'per_page');
                $query['per_page'] = (string) $options->perPage;
            }
            if ($options->folderId !== null && trim($options->folderId) !== '') {
                $query['fld_id'] = trim($options->folderId);
            }
            if ($options->created !== null) {
                $query['created'] = Validation::validateCreatedFilter($options->created);
            }
        }

        $response = $this->transport->get('/file/list', $query, true);
        return DoodStreamJson::parseFileListPage($response, $this->apiKey, $this->maxErrorSnippetLength);
    }

    /**
     * @param string|list<string> $fileCodes
     * @return list<FileStatusItem>
     */
    public function checkStatus(string|array $fileCodes): array
    {
        $query = ['file_code' => Validation::validateFileCodes($fileCodes)];
        $response = $this->transport->get('/file/check', $query, true);
        return DoodStreamJson::parseFileStatusList($response, $this->apiKey, $this->maxErrorSnippetLength);
    }

    /**
     * @param string|list<string> $fileCodes
     * @return list<FileInfoItem>
     */
    public function getInfo(string|array $fileCodes): array
    {
        $query = ['file_code' => Validation::validateFileCodes($fileCodes)];
        $response = $this->transport->get('/file/info', $query, true);
        return DoodStreamJson::parseFileInfoList($response, $this->apiKey, $this->maxErrorSnippetLength);
    }

    /**
     * @param string|list<string> $fileCodes
     * @return list<FileImageItem>
     */
    public function getImages(string|array $fileCodes): array
    {
        $query = ['file_code' => Validation::validateFileCodes($fileCodes)];
        $response = $this->transport->get('/file/image', $query, true);
        return DoodStreamJson::parseFileImageList($response, $this->apiKey, $this->maxErrorSnippetLength);
    }

    public function rename(string $fileCode, string $title): bool
    {
        $query = [
            'file_code' => Validation::requireNonEmpty($fileCode, 'file_code'),
            'title' => Validation::requireNonEmpty($title, 'title'),
        ];

        $response = $this->transport->get('/file/rename', $query, false);
        return DoodStreamJson::parseBoolResult($response, $this->apiKey, $this->maxErrorSnippetLength);
    }

    public function move(string $fileCode, string $folderId): bool
    {
        $query = [
            'file_code' => Validation::requireNonEmpty($fileCode, 'file_code'),
            'fld_id' => Validation::requireNonEmpty($folderId, 'fld_id'),
        ];

        $response = $this->transport->get('/file/move', $query, false);
        return DoodStreamJson::parseBoolResult($response, $this->apiKey, $this->maxErrorSnippetLength);
    }

    /**
     * @return list<FileListItem>
     */
    public function search(string $searchTerm): array
    {
        $query = ['search_term' => Validation::requireNonEmpty($searchTerm, 'search_term')];
        $response = $this->transport->get('/search/videos', $query, true);
        return DoodStreamJson::parseSearchVideos($response, $this->apiKey, $this->maxErrorSnippetLength);
    }
}
