<?php

declare(strict_types=1);

namespace DoodStream\Sdk\Infrastructure;

use DoodStream\Sdk\Domain\AccountInfo;
use DoodStream\Sdk\Domain\AccountStat;
use DoodStream\Sdk\Domain\ApiException;
use DoodStream\Sdk\Domain\AuthenticationException;
use DoodStream\Sdk\Domain\ClonedFile;
use DoodStream\Sdk\Domain\DmcaItem;
use DoodStream\Sdk\Domain\FileImageItem;
use DoodStream\Sdk\Domain\FileInfoItem;
use DoodStream\Sdk\Domain\FileListItem;
use DoodStream\Sdk\Domain\FileListPage;
use DoodStream\Sdk\Domain\FileStatusItem;
use DoodStream\Sdk\Domain\FolderCreated;
use DoodStream\Sdk\Domain\FolderItem;
use DoodStream\Sdk\Domain\FolderListResult;
use DoodStream\Sdk\Domain\HttpResponse;
use DoodStream\Sdk\Domain\NotFoundException;
use DoodStream\Sdk\Domain\RateLimitException;
use DoodStream\Sdk\Domain\RemoteUploadActionResult;
use DoodStream\Sdk\Domain\RemoteUploadAdded;
use DoodStream\Sdk\Domain\RemoteUploadItem;
use DoodStream\Sdk\Domain\RemoteUploadSlots;
use DoodStream\Sdk\Domain\UploadedFile;

final class DoodStreamJson
{
    /** @var list<int> */
    private const NON_2XX_OVERRIDE_ALLOWLIST = [401, 403, 404, 429];

    /** @var list<string> */
    private const AUTH_FAILURE_PHRASES = [
        'invalid key',
        'invalid api key',
        'wrong auth',
    ];

    private function __construct() {}

    /**
     * Resolves the effective status code for retry decisions using the exact same
     * allowlist precedence as envelope error mapping.
     */
    public static function extractEffectiveStatus(HttpResponse $response): int
    {
        $httpStatus = $response->statusCode;
        $isHttp2xx = $httpStatus >= 200 && $httpStatus < 300;
        $trimmed = trim($response->body);
        if ($trimmed === '') {
            return $httpStatus;
        }

        try {
            $decoded = json_decode($trimmed, false, 512, JSON_THROW_ON_ERROR);
        } catch (\JsonException) {
            return $httpStatus;
        }

        if (!$decoded instanceof \stdClass || !property_exists($decoded, 'status')) {
            return $httpStatus;
        }

        $envelopeStatus = self::parseEnvelopeStatusValue($decoded->status);
        if ($envelopeStatus === null) {
            return $httpStatus;
        }

        if ($isHttp2xx) {
            return $envelopeStatus;
        }

        if (in_array($envelopeStatus, self::NON_2XX_OVERRIDE_ALLOWLIST, true)) {
            return $envelopeStatus;
        }

        return $httpStatus;
    }

    public static function parseEnvelopeStatusValue(mixed $value): ?int
    {
        if (is_int($value)) {
            return $value;
        }
        if (is_string($value)) {
            $trimmed = trim($value);
            if (preg_match('/^-?\d+$/', $trimmed) === 1) {
                $filtered = filter_var($trimmed, FILTER_VALIDATE_INT);
                return $filtered !== false ? $filtered : null;
            }
        }
        return null;
    }

    public static function parseAccountInfo(HttpResponse $response, string $apiKey, int $maxSnippet = 256): AccountInfo
    {
        $env = self::decodeAndValidateEnvelope($response, $apiKey, $maxSnippet);
        $result = self::requireObjectResult($env, $response, $apiKey, $maxSnippet, 'account/info');

        $storageLeftRaw = property_exists($result, 'storage_left') ? $result->storage_left : null;
        if (is_string($storageLeftRaw) && strtolower(trim($storageLeftRaw)) === 'unlimited') {
            $storageLeft = null;
            $isUnlimited = true;
        } else {
            $storageLeft = self::requireInt64($storageLeftRaw, 'storage_left', $response, $apiKey, $maxSnippet);
            $isUnlimited = false;
        }

        $premimRaw = property_exists($result, 'premim_expire') ? self::parseNullableTimestamp($result->premim_expire) : null;
        $premiumFallback = property_exists($result, 'premium_expire') ? self::parseNullableTimestamp($result->premium_expire) : null;
        $premiumExpire = $premimRaw ?? $premiumFallback;

        return new AccountInfo(
            email: self::requireString($result, 'email', $response, $apiKey, $maxSnippet),
            balance: self::requireDecimalString($result, 'balance', $response, $apiKey, $maxSnippet),
            storageUsed: self::requireInt64(self::requireProp($result, 'storage_used', $response, $apiKey, $maxSnippet), 'storage_used', $response, $apiKey, $maxSnippet),
            storageLeft: $storageLeft,
            isStorageUnlimited: $isUnlimited,
            premiumExpire: $premiumExpire,
        );
    }

    /** @return list<AccountStat> */
    public static function parseAccountStats(HttpResponse $response, string $apiKey, int $maxSnippet = 256): array
    {
        $env = self::decodeAndValidateEnvelope($response, $apiKey, $maxSnippet);
        if (!property_exists($env, 'result') || $env->result === null) {
            return [];
        }
        if ($env->result instanceof \stdClass && get_object_vars($env->result) === []) {
            return [];
        }
        if (!is_array($env->result)) {
            throw self::shapeError('Expected array, null, or empty object for account/stats result.', $response, $apiKey, $maxSnippet);
        }

        $items = [];
        foreach ($env->result as $row) {
            if (!$row instanceof \stdClass) {
                throw self::shapeError('Expected object element in account/stats result.', $response, $apiKey, $maxSnippet);
            }
            $items[] = new AccountStat(
                day: self::requireString($row, 'day', $response, $apiKey, $maxSnippet),
                downloads: self::requireInt64(self::requireProp($row, 'downloads', $response, $apiKey, $maxSnippet), 'downloads', $response, $apiKey, $maxSnippet),
                views: self::requireInt64(self::requireProp($row, 'views', $response, $apiKey, $maxSnippet), 'views', $response, $apiKey, $maxSnippet),
                profitViews: self::requireDecimalString($row, 'profit_views', $response, $apiKey, $maxSnippet),
                profitTotal: self::requireDecimalString($row, 'profit_total', $response, $apiKey, $maxSnippet),
            );
        }
        return $items;
    }

    /** @return list<DmcaItem> */
    public static function parseDmcaList(HttpResponse $response, string $apiKey, int $maxSnippet = 256): array
    {
        $env = self::decodeAndValidateEnvelope($response, $apiKey, $maxSnippet);
        $rows = self::requireListOrNull($env, $response, $apiKey, $maxSnippet, 'dmca/list');
        $items = [];
        foreach ($rows as $row) {
            if (!$row instanceof \stdClass) {
                throw self::shapeError('Expected object element in dmca/list result.', $response, $apiKey, $maxSnippet);
            }
            $items[] = new DmcaItem(
                fileCode: self::requireStringAny($row, ['file_code', 'filecode'], $response, $apiKey, $maxSnippet),
                folderId: self::requireStringAny($row, ['fld_id', 'folder_id'], $response, $apiKey, $maxSnippet),
                reportedOn: self::requireString($row, 'reported_on', $response, $apiKey, $maxSnippet),
                disabledOn: property_exists($row, 'disabled_on') ? self::parseNullableTimestamp($row->disabled_on) : null,
                protectedDownload: self::requireStringAny($row, ['protected_download', 'protected_dl'], $response, $apiKey, $maxSnippet),
                protectedEmbed: self::requireString($row, 'protected_embed', $response, $apiKey, $maxSnippet),
            );
        }
        return $items;
    }

    public static function parseUploadServer(HttpResponse $response, string $apiKey, int $maxSnippet = 256): string
    {
        $env = self::decodeAndValidateEnvelope($response, $apiKey, $maxSnippet);
        $url = self::requireString($env, 'result', $response, $apiKey, $maxSnippet);
        if (trim($url) === '') {
            throw self::shapeError('Expected non-empty upload server URL in result.', $response, $apiKey, $maxSnippet);
        }
        return trim($url);
    }

    public static function parseUploadedFile(HttpResponse $response, string $apiKey, int $maxSnippet = 256): UploadedFile
    {
        $env = self::decodeAndValidateEnvelope($response, $apiKey, $maxSnippet);
        $rows = self::requireListOrNull($env, $response, $apiKey, $maxSnippet, 'upload/local');
        if ($rows === [] || !$rows[0] instanceof \stdClass) {
            throw self::shapeError('Expected non-empty object array for local upload result.', $response, $apiKey, $maxSnippet);
        }
        $row = $rows[0];
        return new UploadedFile(
            fileCode: self::requireStringAny($row, ['filecode', 'file_code'], $response, $apiKey, $maxSnippet),
            title: self::requireString($row, 'title', $response, $apiKey, $maxSnippet),
            status: self::requireInt64(self::requireProp($row, 'status', $response, $apiKey, $maxSnippet), 'status', $response, $apiKey, $maxSnippet),
            downloadUrl: self::requireString($row, 'download_url', $response, $apiKey, $maxSnippet),
            singleImg: self::requireString($row, 'single_img', $response, $apiKey, $maxSnippet),
            splashImg: self::requireString($row, 'splash_img', $response, $apiKey, $maxSnippet),
            canPlay: self::requireFlag(self::requireProp($row, 'canplay', $response, $apiKey, $maxSnippet), 'canplay', $response, $apiKey, $maxSnippet),
            size: self::requireInt64(self::requireProp($row, 'size', $response, $apiKey, $maxSnippet), 'size', $response, $apiKey, $maxSnippet),
            length: self::requireInt64(self::requireProp($row, 'length', $response, $apiKey, $maxSnippet), 'length', $response, $apiKey, $maxSnippet),
            uploaded: self::requireString($row, 'uploaded', $response, $apiKey, $maxSnippet),
            protectedEmbed: self::requireString($row, 'protected_embed', $response, $apiKey, $maxSnippet),
            protectedDownload: self::requireStringAny($row, ['protected_dl', 'protected_download'], $response, $apiKey, $maxSnippet),
        );
    }

    public static function parseClonedFile(HttpResponse $response, string $apiKey, int $maxSnippet = 256): ClonedFile
    {
        $env = self::decodeAndValidateEnvelope($response, $apiKey, $maxSnippet);
        $result = self::requireObjectResult($env, $response, $apiKey, $maxSnippet, 'file/clone');
        return new ClonedFile(
            fileCode: self::requireStringAny($result, ['filecode', 'file_code'], $response, $apiKey, $maxSnippet),
            embedUrl: self::requireString($result, 'embed_url', $response, $apiKey, $maxSnippet),
            downloadUrl: self::requireString($result, 'download_url', $response, $apiKey, $maxSnippet),
            protectedEmbed: self::requireString($result, 'protected_embed', $response, $apiKey, $maxSnippet),
            protectedDownload: self::requireStringAny($result, ['protected_download', 'protected_dl'], $response, $apiKey, $maxSnippet),
        );
    }

    public static function parseRemoteUploadAdded(HttpResponse $response, string $apiKey, int $maxSnippet = 256): RemoteUploadAdded
    {
        $env = self::decodeAndValidateEnvelope($response, $apiKey, $maxSnippet);
        $result = self::requireObjectResult($env, $response, $apiKey, $maxSnippet, 'upload/url');
        return new RemoteUploadAdded(
            fileCode: self::requireStringAny($result, ['filecode', 'file_code'], $response, $apiKey, $maxSnippet),
            newTitle: property_exists($env, 'new_title') && is_string($env->new_title) ? $env->new_title : '',
            totalSlots: self::requireInt64(self::requireProp($env, 'total_slots', $response, $apiKey, $maxSnippet), 'total_slots', $response, $apiKey, $maxSnippet),
            usedSlots: self::requireInt64(self::requireProp($env, 'used_slots', $response, $apiKey, $maxSnippet), 'used_slots', $response, $apiKey, $maxSnippet),
        );
    }

    /** @return list<RemoteUploadItem> */
    public static function parseRemoteUploadItems(HttpResponse $response, string $apiKey, int $maxSnippet = 256): array
    {
        $env = self::decodeAndValidateEnvelope($response, $apiKey, $maxSnippet);
        $rows = self::requireListOrNull($env, $response, $apiKey, $maxSnippet, 'urlupload/list');
        $items = [];
        foreach ($rows as $row) {
            if (!$row instanceof \stdClass) {
                throw self::shapeError('Expected object element in remote upload list.', $response, $apiKey, $maxSnippet);
            }
            $items[] = new RemoteUploadItem(
                fileCode: self::requireStringAny($row, ['file_code', 'filecode'], $response, $apiKey, $maxSnippet),
                folderId: self::requireStringAny($row, ['folder_id', 'fld_id'], $response, $apiKey, $maxSnippet),
                remoteUrl: self::requireString($row, 'remote_url', $response, $apiKey, $maxSnippet),
                status: self::requireString($row, 'status', $response, $apiKey, $maxSnippet),
                bytesTotal: self::requireInt64(self::requireProp($row, 'bytes_total', $response, $apiKey, $maxSnippet), 'bytes_total', $response, $apiKey, $maxSnippet),
                bytesDownloaded: self::requireInt64(self::requireProp($row, 'bytes_downloaded', $response, $apiKey, $maxSnippet), 'bytes_downloaded', $response, $apiKey, $maxSnippet),
                created: self::requireString($row, 'created', $response, $apiKey, $maxSnippet),
            );
        }
        return $items;
    }

    public static function parseRemoteUploadSlots(HttpResponse $response, string $apiKey, int $maxSnippet = 256): RemoteUploadSlots
    {
        $env = self::decodeAndValidateEnvelope($response, $apiKey, $maxSnippet);
        return new RemoteUploadSlots(
            totalSlots: self::requireInt64(self::requireProp($env, 'total_slots', $response, $apiKey, $maxSnippet), 'total_slots', $response, $apiKey, $maxSnippet),
            usedSlots: self::requireInt64(self::requireProp($env, 'used_slots', $response, $apiKey, $maxSnippet), 'used_slots', $response, $apiKey, $maxSnippet),
        );
    }

    public static function parseRemoteUploadActionResult(HttpResponse $response, string $apiKey, int $maxSnippet = 256): RemoteUploadActionResult
    {
        $env = self::decodeAndValidateEnvelope($response, $apiKey, $maxSnippet);
        $status = self::parseEnvelopeStatusValue($env->status) ?? 200;
        $msg = property_exists($env, 'msg') && is_string($env->msg) ? $env->msg : '';
        $serverTime = property_exists($env, 'server_time') ? self::parseNullableTimestamp($env->server_time) : null;
        return new RemoteUploadActionResult(
            msg: ApiKeyRedactor::redact($msg, $apiKey),
            status: $status,
            serverTime: $serverTime,
        );
    }

    public static function parseFolderCreated(HttpResponse $response, string $apiKey, int $maxSnippet = 256): FolderCreated
    {
        $env = self::decodeAndValidateEnvelope($response, $apiKey, $maxSnippet);
        $result = self::requireObjectResult($env, $response, $apiKey, $maxSnippet, 'folder/create');
        return new FolderCreated(
            folderId: self::requireStringAny($result, ['fld_id', 'folder_id'], $response, $apiKey, $maxSnippet),
        );
    }

    public static function parseFolderList(HttpResponse $response, string $apiKey, int $maxSnippet = 256): FolderListResult
    {
        $env = self::decodeAndValidateEnvelope($response, $apiKey, $maxSnippet);
        $result = self::requireObjectResult($env, $response, $apiKey, $maxSnippet, 'folder/list');

        $folders = [];
        if (property_exists($result, 'folders') && $result->folders !== null) {
            if (!is_array($result->folders)) {
                throw self::shapeError('Expected array or null for folder/list folders.', $response, $apiKey, $maxSnippet);
            }
            foreach ($result->folders as $row) {
                if (!$row instanceof \stdClass) {
                    throw self::shapeError('Expected object element in folder/list folders.', $response, $apiKey, $maxSnippet);
                }
                $folders[] = new FolderItem(
                    folderId: self::requireStringAny($row, ['fld_id', 'folder_id'], $response, $apiKey, $maxSnippet),
                    name: self::requireString($row, 'name', $response, $apiKey, $maxSnippet),
                    code: self::requireString($row, 'code', $response, $apiKey, $maxSnippet),
                );
            }
        }

        $files = [];
        if (property_exists($result, 'files') && $result->files !== null) {
            if (!is_array($result->files)) {
                throw self::shapeError('Expected array or null for folder/list files.', $response, $apiKey, $maxSnippet);
            }
            foreach ($result->files as $row) {
                $files[] = self::parseFileListItem($row, $response, $apiKey, $maxSnippet);
            }
        }

        return new FolderListResult(folders: $folders, files: $files);
    }

    public static function parseFileListPage(HttpResponse $response, string $apiKey, int $maxSnippet = 256): FileListPage
    {
        $env = self::decodeAndValidateEnvelope($response, $apiKey, $maxSnippet);
        $result = self::requireObjectResult($env, $response, $apiKey, $maxSnippet, 'file/list');

        $files = [];
        if (property_exists($result, 'files') && $result->files !== null) {
            if (!is_array($result->files)) {
                throw self::shapeError('Expected array or null for file/list files.', $response, $apiKey, $maxSnippet);
            }
            foreach ($result->files as $row) {
                $files[] = self::parseFileListItem($row, $response, $apiKey, $maxSnippet);
            }
        }

        return new FileListPage(
            totalPages: self::requireInt64(self::requireProp($result, 'total_pages', $response, $apiKey, $maxSnippet), 'total_pages', $response, $apiKey, $maxSnippet),
            resultsTotal: self::requireInt64(self::requireProp($result, 'results_total', $response, $apiKey, $maxSnippet), 'results_total', $response, $apiKey, $maxSnippet),
            results: self::requireInt64(self::requireProp($result, 'results', $response, $apiKey, $maxSnippet), 'results', $response, $apiKey, $maxSnippet),
            files: $files,
        );
    }

    /** @return list<FileStatusItem> */
    public static function parseFileStatusList(HttpResponse $response, string $apiKey, int $maxSnippet = 256): array
    {
        $env = self::decodeAndValidateEnvelope($response, $apiKey, $maxSnippet);
        $rows = self::requireListOrNull($env, $response, $apiKey, $maxSnippet, 'file/check');
        $items = [];
        foreach ($rows as $row) {
            if (!$row instanceof \stdClass) {
                throw self::shapeError('Expected object element in file/check result.', $response, $apiKey, $maxSnippet);
            }
            $items[] = new FileStatusItem(
                fileCode: self::requireStringAny($row, ['filecode', 'file_code'], $response, $apiKey, $maxSnippet),
                status: self::requireString($row, 'status', $response, $apiKey, $maxSnippet),
            );
        }
        return $items;
    }

    /** @return list<FileInfoItem> */
    public static function parseFileInfoList(HttpResponse $response, string $apiKey, int $maxSnippet = 256): array
    {
        $env = self::decodeAndValidateEnvelope($response, $apiKey, $maxSnippet);
        $rows = self::requireListOrNull($env, $response, $apiKey, $maxSnippet, 'file/info');
        $items = [];
        foreach ($rows as $row) {
            if (!$row instanceof \stdClass) {
                throw self::shapeError('Expected object element in file/info result.', $response, $apiKey, $maxSnippet);
            }
            $items[] = new FileInfoItem(
                fileCode: self::requireStringAny($row, ['filecode', 'file_code'], $response, $apiKey, $maxSnippet),
                status: self::requireInt64(self::requireProp($row, 'status', $response, $apiKey, $maxSnippet), 'status', $response, $apiKey, $maxSnippet),
                title: self::requireString($row, 'title', $response, $apiKey, $maxSnippet),
                singleImg: self::requireString($row, 'single_img', $response, $apiKey, $maxSnippet),
                splashImg: self::requireString($row, 'splash_img', $response, $apiKey, $maxSnippet),
                canPlay: self::requireFlag(self::requireProp($row, 'canplay', $response, $apiKey, $maxSnippet), 'canplay', $response, $apiKey, $maxSnippet),
                size: self::requireInt64(self::requireProp($row, 'size', $response, $apiKey, $maxSnippet), 'size', $response, $apiKey, $maxSnippet),
                views: self::requireInt64(self::requireProp($row, 'views', $response, $apiKey, $maxSnippet), 'views', $response, $apiKey, $maxSnippet),
                length: self::requireInt64(self::requireProp($row, 'length', $response, $apiKey, $maxSnippet), 'length', $response, $apiKey, $maxSnippet),
                uploaded: self::requireString($row, 'uploaded', $response, $apiKey, $maxSnippet),
                lastView: property_exists($row, 'last_view') ? self::parseNullableTimestamp($row->last_view) : null,
                protectedEmbed: self::requireString($row, 'protected_embed', $response, $apiKey, $maxSnippet),
                protectedDownload: self::requireStringAny($row, ['protected_dl', 'protected_download'], $response, $apiKey, $maxSnippet),
            );
        }
        return $items;
    }

    /** @return list<FileImageItem> */
    public static function parseFileImageList(HttpResponse $response, string $apiKey, int $maxSnippet = 256): array
    {
        $env = self::decodeAndValidateEnvelope($response, $apiKey, $maxSnippet);
        $rows = self::requireListOrNull($env, $response, $apiKey, $maxSnippet, 'file/image');
        $items = [];
        foreach ($rows as $row) {
            if (!$row instanceof \stdClass) {
                throw self::shapeError('Expected object element in file/image result.', $response, $apiKey, $maxSnippet);
            }
            $items[] = new FileImageItem(
                fileCode: self::requireStringAny($row, ['filecode', 'file_code'], $response, $apiKey, $maxSnippet),
                status: self::requireInt64(self::requireProp($row, 'status', $response, $apiKey, $maxSnippet), 'status', $response, $apiKey, $maxSnippet),
                title: self::requireString($row, 'title', $response, $apiKey, $maxSnippet),
                singleImg: self::requireString($row, 'single_img', $response, $apiKey, $maxSnippet),
                thumbImg: self::requireString($row, 'thumb_img', $response, $apiKey, $maxSnippet),
                splashImg: self::requireString($row, 'splash_img', $response, $apiKey, $maxSnippet),
            );
        }
        return $items;
    }

    public static function parseBoolResult(HttpResponse $response, string $apiKey, int $maxSnippet = 256): bool
    {
        $env = self::decodeAndValidateEnvelope($response, $apiKey, $maxSnippet);
        $value = self::requireProp($env, 'result', $response, $apiKey, $maxSnippet);
        return self::requireFlag($value, 'result', $response, $apiKey, $maxSnippet);
    }

    /** @return list<FileListItem> */
    public static function parseSearchVideos(HttpResponse $response, string $apiKey, int $maxSnippet = 256): array
    {
        $env = self::decodeAndValidateEnvelope($response, $apiKey, $maxSnippet);
        if (!property_exists($env, 'result') || $env->result === null) {
            return [];
        }
        $result = $env->result;
        if ($result instanceof \stdClass && get_object_vars($result) === []) {
            return [];
        }
        if (is_string($result)) {
            $normalized = strtolower(trim($result));
            if ($normalized === '' || $normalized === 'true' || $normalized === 'false') {
                return [];
            }
            throw self::shapeError('Unexpected string result in search/videos response.', $response, $apiKey, $maxSnippet);
        }
        if (!is_array($result)) {
            throw self::shapeError('Unexpected result type in search/videos response.', $response, $apiKey, $maxSnippet);
        }

        $items = [];
        foreach ($result as $row) {
            $items[] = self::parseFileListItem($row, $response, $apiKey, $maxSnippet);
        }
        return $items;
    }

    private static function parseFileListItem(mixed $row, HttpResponse $response, string $apiKey, int $maxSnippet): FileListItem
    {
        if (!$row instanceof \stdClass) {
            throw self::shapeError('Expected object element in file list.', $response, $apiKey, $maxSnippet);
        }
        return new FileListItem(
            fileCode: self::requireStringAny($row, ['file_code', 'filecode'], $response, $apiKey, $maxSnippet),
            folderId: self::requireStringAny($row, ['fld_id', 'folder_id'], $response, $apiKey, $maxSnippet),
            title: self::requireString($row, 'title', $response, $apiKey, $maxSnippet),
            downloadUrl: self::requireString($row, 'download_url', $response, $apiKey, $maxSnippet),
            singleImg: self::requireString($row, 'single_img', $response, $apiKey, $maxSnippet),
            canPlay: self::requireFlag(self::requireProp($row, 'canplay', $response, $apiKey, $maxSnippet), 'canplay', $response, $apiKey, $maxSnippet),
            length: self::requireInt64(self::requireProp($row, 'length', $response, $apiKey, $maxSnippet), 'length', $response, $apiKey, $maxSnippet),
            views: self::requireInt64(self::requireProp($row, 'views', $response, $apiKey, $maxSnippet), 'views', $response, $apiKey, $maxSnippet),
            uploaded: self::requireString($row, 'uploaded', $response, $apiKey, $maxSnippet),
            isPublic: self::requireFlag(self::requireProp($row, 'public', $response, $apiKey, $maxSnippet), 'public', $response, $apiKey, $maxSnippet),
        );
    }

    private static function decodeAndValidateEnvelope(HttpResponse $response, string $apiKey, int $maxSnippet): \stdClass
    {
        $httpStatus = $response->statusCode;
        $isHttp2xx = $httpStatus >= 200 && $httpStatus < 300;
        $snippet = ApiKeyRedactor::redactAndTruncate($response->body, $apiKey, $maxSnippet);

        $decoded = null;
        $jsonError = false;
        if (trim($response->body) !== '') {
            try {
                $decoded = json_decode($response->body, false, 512, JSON_THROW_ON_ERROR);
            } catch (\JsonException) {
                $jsonError = true;
            }
        } else {
            $jsonError = true;
        }

        if ($jsonError || !$decoded instanceof \stdClass) {
            $msg = $isHttp2xx
                ? "Invalid JSON envelope in HTTP {$httpStatus} response: {$snippet}"
                : "HTTP {$httpStatus} non-JSON response: {$snippet}";
            throw self::buildApiException($httpStatus, $httpStatus, null, null, null, $snippet, $msg, $isHttp2xx, $response, $apiKey);
        }

        $envelopeStatus = property_exists($decoded, 'status')
            ? self::parseEnvelopeStatusValue($decoded->status)
            : null;
        $apiMessage = property_exists($decoded, 'msg') && is_string($decoded->msg)
            ? ApiKeyRedactor::redact($decoded->msg, $apiKey)
            : null;
        $serverTime = property_exists($decoded, 'server_time')
            ? self::parseNullableTimestamp($decoded->server_time)
            : null;

        if ($isHttp2xx) {
            if ($envelopeStatus === null) {
                if (self::isAuthFailureMessage($apiMessage)) {
                    throw new AuthenticationException(
                        $apiMessage ?? 'Authentication failed',
                        $httpStatus,
                        null,
                        $apiMessage,
                        $serverTime,
                        $snippet,
                    );
                }
                throw new ApiException(
                    "Missing or invalid envelope status in HTTP {$httpStatus} response: {$snippet}",
                    $httpStatus,
                    null,
                    $apiMessage,
                    $serverTime,
                    $snippet,
                );
            }

            if ($envelopeStatus !== 200) {
                $message = $apiMessage !== null && $apiMessage !== ''
                    ? $apiMessage
                    : "DoodStream API error status {$envelopeStatus}";
                throw self::buildApiException(
                    $envelopeStatus,
                    $httpStatus,
                    $envelopeStatus,
                    $apiMessage,
                    $serverTime,
                    $snippet,
                    $message,
                    true,
                    $response,
                    $apiKey,
                );
            }

            return $decoded;
        }

        // Non-2xx HTTP status (including 3xx, 4xx, 5xx):
        // Override with envelope status ONLY when envelope status is in {401, 403, 404, 429}.
        $effectiveStatus = ($envelopeStatus !== null && in_array($envelopeStatus, self::NON_2XX_OVERRIDE_ALLOWLIST, true))
            ? $envelopeStatus
            : $httpStatus;

        $message = $apiMessage !== null && $apiMessage !== ''
            ? $apiMessage
            : "HTTP {$httpStatus} error: {$snippet}";

        throw self::buildApiException(
            $effectiveStatus,
            $httpStatus,
            $envelopeStatus,
            $apiMessage,
            $serverTime,
            $snippet,
            $message,
            false,
            $response,
            $apiKey,
        );
    }

    private static function buildApiException(
        int $effectiveStatus,
        int $httpStatus,
        ?int $apiStatus,
        ?string $apiMessage,
        ?string $serverTime,
        string $snippet,
        string $message,
        bool $isHttp2xx,
        HttpResponse $response,
        string $apiKey,
    ): ApiException {
        $safeMessage = ApiKeyRedactor::redact($message, $apiKey);
        if ($effectiveStatus === 401 || $effectiveStatus === 403) {
            return new AuthenticationException($safeMessage, $httpStatus, $apiStatus, $apiMessage, $serverTime, $snippet);
        }
        if ($effectiveStatus === 404) {
            return new NotFoundException($safeMessage, $httpStatus, $apiStatus, $apiMessage, $serverTime, $snippet);
        }
        if ($effectiveStatus === 429) {
            $retryAfter = self::parseRetryAfterSecondsHeader($response->getHeaderLine('Retry-After'));
            return new RateLimitException($safeMessage, $httpStatus, $apiStatus, $apiMessage, $serverTime, $snippet, $retryAfter);
        }
        if ($isHttp2xx && self::isAuthFailureMessage($apiMessage)) {
            return new AuthenticationException($safeMessage, $httpStatus, $apiStatus, $apiMessage, $serverTime, $snippet);
        }
        return new ApiException($safeMessage, $httpStatus, $apiStatus, $apiMessage, $serverTime, $snippet);
    }

    /**
     * Strictly matches ONLY the 3 canonical auth-failure phrases so unrelated
     * 404/500 responses mentioning "forbidden" are not reclassified.
     */
    private static function isAuthFailureMessage(?string $message): bool
    {
        if ($message === null || $message === '') {
            return false;
        }
        $lower = strtolower($message);
        foreach (self::AUTH_FAILURE_PHRASES as $phrase) {
            if (str_contains($lower, $phrase)) {
                return true;
            }
        }
        return false;
    }

    /**
     * Parses Retry-After header (numeric seconds or HTTP-date) into delay milliseconds
     * capped at $maxDelayMs, guarding against NaN, Inf, -Inf, negative, and overflow.
     */
    public static function parseRetryAfterMs(?string $header, int $maxDelayMs): ?int
    {
        $seconds = self::parseRetryAfterDiffSeconds($header);
        if ($seconds === null) {
            return null;
        }
        if ($seconds <= 0.0) {
            return 0;
        }
        $maxSeconds = $maxDelayMs / 1000.0;
        if ($seconds >= $maxSeconds) {
            return $maxDelayMs;
        }
        return (int) ceil($seconds * 1000.0);
    }

    private static function parseRetryAfterSecondsHeader(?string $header): ?int
    {
        $seconds = self::parseRetryAfterDiffSeconds($header);
        if ($seconds === null) {
            return null;
        }
        if ($seconds <= 0.0) {
            return 0;
        }
        $ceiled = ceil($seconds);
        // On 64-bit PHP, (float) PHP_INT_MAX rounds up to 2^63 (9223372036854775808.0).
        // Reject >= (float) PHP_INT_MAX so casting to int cannot overflow to PHP_INT_MIN.
        if (!is_finite($ceiled) || $ceiled >= (float) PHP_INT_MAX) {
            return null;
        }
        return (int) $ceiled;
    }

    private static function parseRetryAfterDiffSeconds(?string $header): ?float
    {
        if ($header === null) {
            return null;
        }
        $trimmed = trim($header);
        if ($trimmed === '') {
            return null;
        }

        if (is_numeric($trimmed)) {
            $seconds = (float) $trimmed;
            if (!is_finite($seconds) || $seconds < 0.0) {
                return null;
            }
            return $seconds;
        }

        // Reject literal NaN / Inf / -Inf / Infinity strings explicitly.
        $lower = strtolower($trimmed);
        if (in_array($lower, ['nan', 'inf', '-inf', '+inf', 'infinity', '-infinity', '+infinity'], true)) {
            return null;
        }

        // Try RFC 7231 / HTTP-date format without deprecated DateTimeInterface::RFC7231 (PHP 8.5+).
        $parsed = \DateTimeImmutable::createFromFormat('D, d M Y H:i:s \G\M\T', $trimmed, new \DateTimeZone('GMT'));
        if ($parsed !== false) {
            $diff = (float) ($parsed->getTimestamp() - time());
            return is_finite($diff) ? max(0.0, $diff) : null;
        }

        $timestamp = strtotime($trimmed);
        if ($timestamp === false) {
            return null;
        }
        $diff = (float) ($timestamp - time());
        return is_finite($diff) ? max(0.0, $diff) : null;
    }

    private static function requireObjectResult(\stdClass $env, HttpResponse $response, string $apiKey, int $maxSnippet, string $op): \stdClass
    {
        if (!property_exists($env, 'result') || !$env->result instanceof \stdClass) {
            throw self::shapeError("Expected object result for {$op}.", $response, $apiKey, $maxSnippet);
        }
        return $env->result;
    }

    /** @return list<mixed> */
    private static function requireListOrNull(\stdClass $env, HttpResponse $response, string $apiKey, int $maxSnippet, string $op): array
    {
        if (!property_exists($env, 'result') || $env->result === null) {
            return [];
        }
        if (!is_array($env->result)) {
            throw self::shapeError("Expected array or null result for {$op}.", $response, $apiKey, $maxSnippet);
        }
        return $env->result;
    }

    private static function requireProp(\stdClass $obj, string $key, HttpResponse $response, string $apiKey, int $maxSnippet): mixed
    {
        if (!property_exists($obj, $key)) {
            throw self::shapeError("Missing required field '{$key}'.", $response, $apiKey, $maxSnippet);
        }
        return $obj->{$key};
    }

    private static function requireString(\stdClass $obj, string $key, HttpResponse $response, string $apiKey, int $maxSnippet): string
    {
        $val = self::requireProp($obj, $key, $response, $apiKey, $maxSnippet);
        if (is_string($val)) {
            return $val;
        }
        if (is_int($val)) {
            return (string) $val;
        }
        throw self::shapeError("Expected string for field '{$key}'.", $response, $apiKey, $maxSnippet);
    }

    /** @param list<string> $keys */
    private static function requireStringAny(\stdClass $obj, array $keys, HttpResponse $response, string $apiKey, int $maxSnippet): string
    {
        foreach ($keys as $key) {
            if (property_exists($obj, $key) && $obj->{$key} !== null) {
                $val = $obj->{$key};
                if (is_string($val)) {
                    return $val;
                }
                if (is_int($val)) {
                    return (string) $val;
                }
                throw self::shapeError("Expected string for field '{$key}'.", $response, $apiKey, $maxSnippet);
            }
        }
        $joined = implode('|', $keys);
        throw self::shapeError("Missing required field '{$joined}'.", $response, $apiKey, $maxSnippet);
    }

    private static function requireDecimalString(\stdClass $obj, string $key, HttpResponse $response, string $apiKey, int $maxSnippet): string
    {
        $val = self::requireProp($obj, $key, $response, $apiKey, $maxSnippet);
        if (is_string($val)) {
            $trimmed = trim($val);
            if ($trimmed === '' || preg_match('/^-?\d+(?:\.\d+)?$/', $trimmed) !== 1) {
                throw self::shapeError("Expected decimal string for field '{$key}'.", $response, $apiKey, $maxSnippet);
            }
            return $trimmed;
        }
        if (is_int($val)) {
            return (string) $val;
        }
        if (is_float($val) && is_finite($val)) {
            return number_format($val, 5, '.', '');
        }
        throw self::shapeError("Expected decimal value for field '{$key}'.", $response, $apiKey, $maxSnippet);
    }

    private static function requireInt64(mixed $value, string $field, HttpResponse $response, string $apiKey, int $maxSnippet): int
    {
        if (is_int($value)) {
            return $value;
        }
        if (is_string($value)) {
            $trimmed = trim($value);
            if (preg_match('/^-?\d+$/', $trimmed) === 1) {
                $filtered = filter_var($trimmed, FILTER_VALIDATE_INT);
                if ($filtered !== false) {
                    return $filtered;
                }
            }
        }
        throw self::shapeError("Expected integer or numeric string for field '{$field}'.", $response, $apiKey, $maxSnippet);
    }

    private static function requireFlag(mixed $value, string $field, HttpResponse $response, string $apiKey, int $maxSnippet): bool
    {
        if (is_bool($value)) {
            return $value;
        }
        if (is_int($value)) {
            if ($value === 1) {
                return true;
            }
            if ($value === 0) {
                return false;
            }
        }
        if (is_string($value)) {
            $normalized = strtolower(trim($value));
            if ($normalized === 'true' || $normalized === '1') {
                return true;
            }
            if ($normalized === 'false' || $normalized === '0') {
                return false;
            }
        }
        throw self::shapeError("Expected boolean flag for field '{$field}'.", $response, $apiKey, $maxSnippet);
    }

    private static function parseNullableTimestamp(mixed $value): ?string
    {
        if ($value === null) {
            return null;
        }
        if (!is_string($value)) {
            return null;
        }
        $trimmed = trim($value);
        return $trimmed === '' ? null : $trimmed;
    }

    private static function shapeError(string $detail, HttpResponse $response, string $apiKey, int $maxSnippet): ApiException
    {
        $snippet = ApiKeyRedactor::redactAndTruncate($response->body, $apiKey, $maxSnippet);
        return new ApiException(
            ApiKeyRedactor::redact("{$detail} Snippet: {$snippet}", $apiKey),
            $response->statusCode,
            null,
            null,
            null,
            $snippet,
        );
    }
}
