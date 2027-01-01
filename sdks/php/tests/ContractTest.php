<?php

declare(strict_types=1);

namespace DoodStream\Sdk\Tests;

use DoodStream\Sdk\Domain\ApiException;
use DoodStream\Sdk\Domain\AuthenticationException;
use DoodStream\Sdk\Domain\DoodStreamConfig;
use DoodStream\Sdk\Domain\HttpResponse;
use DoodStream\Sdk\Domain\HttpTransportInterface;
use DoodStream\Sdk\Domain\ListFilesOptions;
use DoodStream\Sdk\Domain\NotFoundException;
use DoodStream\Sdk\Domain\RateLimitException;
use DoodStream\Sdk\Domain\RetryPolicy;
use DoodStream\Sdk\Domain\AddRemoteUploadOptions;
use DoodStream\Sdk\Domain\RemoteUploadActionOptions;
use DoodStream\Sdk\DoodStreamClient;
use GuzzleHttp\Psr7\Utils;
use PHPUnit\Framework\Attributes\DataProvider;
use PHPUnit\Framework\Attributes\Test;
use PHPUnit\Framework\TestCase;

final class ContractTest extends TestCase
{
    private const API_KEY = 'secret_test_key_12345';
    private const FIXTURE_DIR = __DIR__ . '/../../../spec/fixtures';

    private function fixture(string $name): string
    {
        $path = self::FIXTURE_DIR . '/' . $name;
        self::assertFileExists($path, "Missing canonical fixture: {$name}");
        $contents = file_get_contents($path);
        self::assertIsString($contents);
        return $contents;
    }

    /**
     * @param list<HttpResponse> $responses
     * @return array{0: DoodStreamClient, 1: object}
     */
    private function createStubbedClient(array $responses): array
    {
        $transport = new class ($responses) implements HttpTransportInterface {
            /** @var list<array{method: string, target: string, query: array<string, string>, idempotent: bool}> */
            public array $calls = [];
            private int $index = 0;

            /** @param list<HttpResponse> $responses */
            public function __construct(private readonly array $responses) {}

            public function get(string $path, array $query, bool $idempotent): HttpResponse
            {
                $this->calls[] = [
                    'method' => 'GET',
                    'target' => $path,
                    'query' => $query,
                    'idempotent' => $idempotent,
                ];
                return $this->responses[$this->index++] ?? throw new \LogicException('No more stubbed responses');
            }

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
                $this->calls[] = [
                    'method' => 'POST',
                    'target' => $url,
                    'query' => $fields,
                    'idempotent' => false,
                ];
                return $this->responses[$this->index++] ?? throw new \LogicException('No more stubbed responses');
            }
        };

        $config = new DoodStreamConfig(
            apiKey: self::API_KEY,
            retryPolicy: RetryPolicy::noRetry(),
        );
        $client = new DoodStreamClient(config: $config, transport: $transport);

        return [$client, $transport];
    }

    #[Test]
    public function parsesAll21OperationsAndCanonicalHappyFixtures(): void
    {
        [$client, $transport] = $this->createStubbedClient([
            new HttpResponse(200, $this->fixture('account_info.json')),
            new HttpResponse(200, $this->fixture('account_stats.json')),
            new HttpResponse(200, $this->fixture('dmca_list.json')),
            new HttpResponse(200, $this->fixture('upload_server.json')),
            new HttpResponse(200, $this->fixture('upload_local_file.json')),
            new HttpResponse(200, $this->fixture('file_clone.json')),
            new HttpResponse(200, $this->fixture('remote_upload_add.json')),
            new HttpResponse(200, $this->fixture('remote_upload_list.json')),
            new HttpResponse(200, $this->fixture('remote_upload_status.json')),
            new HttpResponse(200, $this->fixture('remote_upload_slots.json')),
            new HttpResponse(200, $this->fixture('remote_upload_actions.json')),
            new HttpResponse(200, $this->fixture('folder_create.json')),
            new HttpResponse(200, $this->fixture('folder_rename.json')),
            new HttpResponse(200, $this->fixture('folder_list.json')),
            new HttpResponse(200, $this->fixture('file_list.json')),
            new HttpResponse(200, $this->fixture('file_check.json')),
            new HttpResponse(200, $this->fixture('file_info.json')),
            new HttpResponse(200, $this->fixture('file_image.json')),
            new HttpResponse(200, $this->fixture('file_rename.json')),
            new HttpResponse(200, $this->fixture('file_move.json')),
            new HttpResponse(200, $this->fixture('search_videos.json')),
        ]);

        // 1. Account info
        $info = $client->account()->getInfo();
        self::assertSame('email@test.com', $info->email);
        self::assertSame('0.00000', $info->balance);
        self::assertSame(24186265, $info->storageUsed);
        self::assertSame(128824832615, $info->storageLeft);
        self::assertFalse($info->isStorageUnlimited);
        self::assertSame('2025-10-24 21:00:00', $info->premiumExpire);

        // 2. Account stats
        $stats = $client->account()->getStats(last: 7, fromDate: '2017-08-11', toDate: '2017-08-12');
        self::assertCount(2, $stats);
        self::assertSame('2017-08-11', $stats[0]->day);
        self::assertSame(0, $stats[0]->downloads);
        self::assertSame('0.00000', $stats[0]->profitTotal);

        // 3. DMCA list
        $dmca = $client->account()->getDmcaList(perPage: 50, page: 1);
        self::assertCount(1, $dmca);
        self::assertSame('xxx', $dmca[0]->fileCode);
        self::assertSame('0', $dmca[0]->folderId);

        // 4. Upload server
        $uploadServer = $client->upload()->getServer();
        self::assertSame('https://xxx.cloudatacdn.com/upload/01', $uploadServer);

        // 5. Upload local file
        $uploaded = $client->upload()->uploadLocalFile(
            $uploadServer,
            Utils::streamFor('video-bytes'),
            'test.mp4',
            folderId: '123',
        );
        self::assertSame('xxx', $uploaded->fileCode);
        self::assertSame(123456, $uploaded->size);
        self::assertSame(123456, $uploaded->length);
        self::assertTrue($uploaded->canPlay);
        self::assertSame('https://dood.to/d/zzz', $uploaded->protectedDownload);

        // 6. Clone file
        $cloned = $client->upload()->cloneFile('xxx', folderId: '123');
        self::assertSame('xxx', $cloned->fileCode);
        self::assertSame('https://dood.la/d/yyy', $cloned->protectedDownload);

        // 7. Remote upload add
        $added = $client->remoteUpload()->add(
            'https://example.com/video.mp4',
            new AddRemoteUploadOptions(folderId: '0', newTitle: 'My Video'),
        );
        self::assertSame('98zukoh5jqiw', $added->fileCode);
        self::assertSame(100, $added->totalSlots);
        self::assertSame(0, $added->usedSlots);

        // 8. Remote upload list
        $remoteList = $client->remoteUpload()->list();
        self::assertCount(1, $remoteList);
        self::assertSame('98zukoh5jqiw', $remoteList[0]->fileCode);
        self::assertSame('0', $remoteList[0]->folderId);

        // 9. Remote upload status
        $remoteStatus = $client->remoteUpload()->getStatus('hjsnr087johj');
        self::assertCount(1, $remoteStatus);
        self::assertSame('hjsnr087johj', $remoteStatus[0]->fileCode);

        // 10. Remote upload slots
        $slots = $client->remoteUpload()->getSlots();
        self::assertSame(100, $slots->totalSlots);
        self::assertSame(10, $slots->usedSlots);

        // 11. Remote upload actions
        $actionResult = $client->remoteUpload()->performActions(new RemoteUploadActionOptions(restartErrors: true));
        self::assertSame('Errors restarted', $actionResult->msg);
        self::assertSame(200, $actionResult->status);
        self::assertSame('2017-08-11 04:30:07', $actionResult->serverTime);

        // 12. Folder create
        $created = $client->folders()->create('Movies', parentId: '0');
        self::assertSame('1234567', $created->folderId);

        // 13. Folder rename
        self::assertTrue($client->folders()->rename('1234567', 'Archive'));

        // 14. Folder list
        $folderList = $client->folders()->list('0', onlyFolders: false);
        self::assertCount(1, $folderList->folders);
        self::assertSame('123', $folderList->folders[0]->folderId);
        self::assertCount(1, $folderList->files);
        self::assertTrue($folderList->files[0]->isPublic);
        self::assertTrue($folderList->files[0]->canPlay);
        self::assertSame(1234, $folderList->files[0]->length);

        // 15. File list
        $filePage = $client->files()->list(new ListFilesOptions(page: 1, perPage: 20, folderId: '0', created: '60'));
        self::assertSame(1, $filePage->totalPages);
        self::assertSame(1, $filePage->resultsTotal);
        self::assertSame(1, $filePage->results);
        self::assertCount(1, $filePage->files);
        self::assertTrue($filePage->files[0]->isPublic);

        // 16. File check
        $checks = $client->files()->checkStatus(['xxx', 'yyy']);
        self::assertCount(1, $checks);
        self::assertSame('Active', $checks[0]->status);
        self::assertSame('xxx,yyy', $transport->calls[15]['query']['file_code']);

        // 17. File info
        $infos = $client->files()->getInfo('xxx');
        self::assertCount(1, $infos);
        self::assertNull($infos[0]->lastView);
        self::assertSame('/d/zzz', $infos[0]->protectedDownload);

        // 18. File images
        $images = $client->files()->getImages('xxx');
        self::assertCount(1, $images);
        self::assertSame('https://img.doodcdn.io/thumbnails/xxx.jpg', $images[0]->thumbImg);

        // 19. File rename
        self::assertTrue($client->files()->rename('xxx', 'New Title'));

        // 20. File move
        self::assertTrue($client->files()->move('xxx', '0'));

        // 21. Search videos
        $found = $client->files()->search('test');
        self::assertCount(1, $found);
        self::assertSame('xxx', $found[0]->fileCode);
        self::assertTrue($found[0]->isPublic);

        self::assertCount(21, $transport->calls);
    }

    #[Test]
    public function parsesAllQuirkAndErrorCanonicalFixtures(): void
    {
        [$client] = $this->createStubbedClient([
            new HttpResponse(200, $this->fixture('account_info_premium_typo_and_string_storage.json')),
            new HttpResponse(200, $this->fixture('account_info_unlimited_storage.json')),
            new HttpResponse(200, $this->fixture('account_stats_empty_object.json')),
            new HttpResponse(200, $this->fixture('folder_rename_string_true.json')),
            new HttpResponse(200, $this->fixture('folder_list_only_folders_missing_files.json')),
            new HttpResponse(200, $this->fixture('file_list_public_field.json')),
            new HttpResponse(200, $this->fixture('search_videos_live_array.json')),
            new HttpResponse(200, $this->fixture('search_videos_doc_string_true.json')),
        ]);

        $typoInfo = $client->account()->getInfo();
        self::assertSame(128824832615, $typoInfo->storageLeft);
        self::assertFalse($typoInfo->isStorageUnlimited);

        $unlimitedInfo = $client->account()->getInfo();
        self::assertNull($unlimitedInfo->storageLeft);
        self::assertTrue($unlimitedInfo->isStorageUnlimited);

        self::assertSame([], $client->account()->getStats());
        self::assertTrue($client->folders()->rename('1', 'Renamed'));

        $onlyFolders = $client->folders()->list('0', onlyFolders: true);
        self::assertCount(1, $onlyFolders->folders);
        self::assertSame([], $onlyFolders->files);

        $publicFiles = $client->files()->list();
        self::assertCount(2, $publicFiles->files);
        self::assertTrue($publicFiles->files[0]->isPublic);
        self::assertFalse($publicFiles->files[1]->isPublic);

        $liveSearch = $client->files()->search('live');
        self::assertCount(1, $liveSearch);

        $docSearch = $client->files()->search('doc');
        self::assertSame([], $docSearch);
    }

    #[Test]
    public function mapsCanonicalErrorFixtures(): void
    {
        [$client] = $this->createStubbedClient([
            new HttpResponse(200, $this->fixture('error_rate_limit_429_string_status.json')),
            new HttpResponse(200, $this->fixture('error_invalid_key_403.json')),
            new HttpResponse(200, $this->fixture('error_not_found_404.json')),
            new HttpResponse(502, $this->fixture('upload_cdn_html_error.txt')),
        ]);

        try {
            $client->account()->getInfo();
            self::fail('Expected RateLimitException');
        } catch (RateLimitException $e) {
            self::assertSame(429, $e->apiStatus);
            self::assertSame('Too Many Requests', $e->apiMessage);
        }

        try {
            $client->account()->getInfo();
            self::fail('Expected AuthenticationException');
        } catch (AuthenticationException $e) {
            self::assertSame(403, $e->apiStatus);
        }

        try {
            $client->account()->getInfo();
            self::fail('Expected NotFoundException');
        } catch (NotFoundException $e) {
            self::assertSame(404, $e->apiStatus);
        }

        try {
            $client->upload()->uploadLocalFile('https://cdn.example/upload/01', Utils::streamFor('x'), 'a.mp4');
            self::fail('Expected ApiException for HTML 502');
        } catch (ApiException $e) {
            self::assertSame(502, $e->httpStatus);
            self::assertNotNull($e->responseSnippet);
            self::assertStringContainsString('502 Bad Gateway', $e->responseSnippet);
        }
    }

    #[Test]
    public function fallsBackFromEmptyPremimExpireToPremiumExpire(): void
    {
        $payload = json_encode([
            'msg' => 'OK',
            'status' => 200,
            'server_time' => '2026-01-01 00:00:00',
            'result' => [
                'email' => 'u@example.com',
                'balance' => '1.23000',
                'storage_used' => '100',
                'storage_left' => '200',
                'premim_expire' => '',
                'premium_expire' => '2028-05-01 12:00:00',
            ],
        ], JSON_THROW_ON_ERROR);

        [$client] = $this->createStubbedClient([new HttpResponse(200, $payload)]);
        $info = $client->account()->getInfo();
        self::assertSame('2028-05-01 12:00:00', $info->premiumExpire);
    }

    #[Test]
    public function enforcesHttp429PrecedenceOverBody500AndAllowlistOverrides(): void
    {
        [$client] = $this->createStubbedClient([
            new HttpResponse(429, '{"msg":"Error","status":500}'),
            new HttpResponse(500, '{"msg":"Too Many Requests","status":"429"}'),
            new HttpResponse(500, '{"msg":"Not Found","status":404}'),
            new HttpResponse(500, '{"msg":"Invalid key","status":403}'),
            new HttpResponse(500, '{"msg":"OK","status":200,"result":{}}'),
            new HttpResponse(307, '{"msg":"Redirect","status":200,"result":{}}'),
            new HttpResponse(302, '<html>redirect</html>'),
        ]);

        self::assertThrows(RateLimitException::class, fn () => $client->account()->getInfo());
        self::assertThrows(RateLimitException::class, fn () => $client->account()->getInfo());
        self::assertThrows(NotFoundException::class, fn () => $client->account()->getInfo());
        self::assertThrows(AuthenticationException::class, fn () => $client->account()->getInfo());

        try {
            $client->account()->getInfo();
            self::fail('Expected ApiException for HTTP 500 + body 200');
        } catch (ApiException $e) {
            self::assertSame(500, $e->httpStatus);
        }

        try {
            $client->account()->getInfo();
            self::fail('Expected ApiException for HTTP 307 + body 200');
        } catch (ApiException $e) {
            self::assertSame(307, $e->httpStatus);
        }

        try {
            $client->account()->getInfo();
            self::fail('Expected ApiException for HTTP 302 non-JSON');
        } catch (ApiException $e) {
            self::assertSame(302, $e->httpStatus);
        }
    }

    #[Test]
    public function rejectsMissingOrNullStatusOnHttp2xxUnlessCanonicalAuthPhrase(): void
    {
        [$client] = $this->createStubbedClient([
            new HttpResponse(200, '{"msg":"Invalid key","result":null}'),
            new HttpResponse(200, '{"msg":"Invalid API key","status":null}'),
            new HttpResponse(200, '{"msg":"Wrong auth"}'),
            new HttpResponse(200, '{"msg":"Forbidden resource"}'),
            new HttpResponse(200, '{"msg":"OK","result":[]}'),
        ]);

        self::assertThrows(AuthenticationException::class, fn () => $client->account()->getDmcaList());
        self::assertThrows(AuthenticationException::class, fn () => $client->account()->getDmcaList());
        self::assertThrows(AuthenticationException::class, fn () => $client->account()->getDmcaList());

        try {
            $client->account()->getDmcaList();
            self::fail('Expected ApiException (not AuthenticationException) for non-canonical phrase');
        } catch (ApiException $e) {
            self::assertNotInstanceOf(AuthenticationException::class, $e);
        }

        self::assertThrows(ApiException::class, fn () => $client->account()->getDmcaList());
    }

    #[Test]
    public function doesNotReclassify404Or500MentioningForbiddenAsAuthError(): void
    {
        [$client] = $this->createStubbedClient([
            new HttpResponse(404, '{"msg":"File is forbidden to view","status":404}'),
            new HttpResponse(500, '{"msg":"Access forbidden upstream","status":500}'),
        ]);

        try {
            $client->files()->getInfo('xxx');
            self::fail('Expected NotFoundException');
        } catch (NotFoundException $e) {
            self::assertSame(404, $e->httpStatus);
        }

        try {
            $client->files()->getInfo('xxx');
            self::fail('Expected ApiException');
        } catch (ApiException $e) {
            self::assertNotInstanceOf(AuthenticationException::class, $e);
            self::assertSame(500, $e->httpStatus);
        }
    }

    #[Test]
    #[DataProvider('invalidSearchResultProvider')]
    public function rejectsUnexpectedSearchVideosShapes(string $body): void
    {
        [$client] = $this->createStubbedClient([new HttpResponse(200, $body)]);
        $this->expectException(ApiException::class);
        $client->files()->search('q');
    }

    /** @return iterable<string, array{0: string}> */
    public static function invalidSearchResultProvider(): iterable
    {
        yield 'arbitrary string' => ['{"msg":"OK","status":200,"result":"unexpected"}'];
        yield 'non-empty object' => ['{"msg":"OK","status":200,"result":{"foo":"bar"}}'];
        yield 'integer result' => ['{"msg":"OK","status":200,"result":123}'];
        yield 'bool false literal' => ['{"msg":"OK","status":200,"result":false}'];
    }

    #[Test]
    #[DataProvider('validEmptySearchResultProvider')]
    public function allowsCanonicalEmptySearchVideosShapes(string $body): void
    {
        [$client] = $this->createStubbedClient([new HttpResponse(200, $body)]);
        self::assertSame([], $client->files()->search('q'));
    }

    /** @return iterable<string, array{0: string}> */
    public static function validEmptySearchResultProvider(): iterable
    {
        yield 'missing result' => ['{"msg":"OK","status":200}'];
        yield 'null result' => ['{"msg":"OK","status":200,"result":null}'];
        yield 'empty string' => ['{"msg":"OK","status":200,"result":""}'];
        yield 'string true' => ['{"msg":"OK","status":200,"result":" TRUE "}'];
        yield 'string false' => ['{"msg":"OK","status":200,"result":"false"}'];
        yield 'empty object' => ['{"msg":"OK","status":200,"result":{}}'];
    }

    #[Test]
    public function rejectsUnexpectedStatsAndListShapesWithRedactedSnippet(): void
    {
        $key = self::API_KEY;
        [$client] = $this->createStubbedClient([
            new HttpResponse(200, '{"msg":"OK","status":200,"result":{"bad":"' . $key . '"}}'),
            new HttpResponse(200, '{"msg":"OK","status":200,"result":"bad-' . $key . '"}'),
            new HttpResponse(200, '{"msg":"OK","status":200,"result":{"not":"array","key":"' . $key . '"}}'),
            new HttpResponse(200, '{"msg":"OK","status":200,"result":{"folders":{}}}'),
        ]);

        foreach ([
            fn () => $client->account()->getStats(),
            fn () => $client->account()->getStats(),
            fn () => $client->account()->getDmcaList(),
            fn () => $client->folders()->list(),
        ] as $call) {
            try {
                $call();
                self::fail('Expected ApiException for unexpected shape');
            } catch (ApiException $e) {
                self::assertStringNotContainsString($key, $e->getMessage());
                self::assertStringNotContainsString($key, (string) $e->responseSnippet);
            }
        }
    }

    #[Test]
    public function verifiesAll33ManifestFixturesArePresent(): void
    {
        $manifest = json_decode($this->fixture('manifest.json'), false, 512, JSON_THROW_ON_ERROR);
        self::assertCount(33, $manifest->fixtures);
        foreach ($manifest->fixtures as $entry) {
            self::assertFileExists(self::FIXTURE_DIR . '/' . $entry->file);
        }
    }

    /** @param class-string<\Throwable> $expected */
    private static function assertThrows(string $expected, callable $fn): void
    {
        try {
            $fn();
        } catch (\Throwable $e) {
            self::assertInstanceOf($expected, $e);
            return;
        }
        self::fail("Expected exception {$expected} was not thrown.");
    }
}
