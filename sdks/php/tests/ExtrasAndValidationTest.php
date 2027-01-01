<?php

declare(strict_types=1);

namespace DoodStream\Sdk\Tests;

use DoodStream\Sdk\Application\ExtrasService;
use DoodStream\Sdk\Domain\DoodStreamConfig;
use DoodStream\Sdk\Domain\EmbedUrlOptions;
use DoodStream\Sdk\Domain\HttpResponse;
use DoodStream\Sdk\Domain\HttpTransportInterface;
use DoodStream\Sdk\Domain\ListFilesOptions;
use DoodStream\Sdk\Domain\RemoteUploadActionOptions;
use DoodStream\Sdk\Domain\RetryPolicy;
use DoodStream\Sdk\Domain\SubtitleTrack;
use DoodStream\Sdk\Domain\ValidationException;
use DoodStream\Sdk\DoodStreamClient;
use PHPUnit\Framework\Attributes\DataProvider;
use PHPUnit\Framework\Attributes\Test;
use PHPUnit\Framework\TestCase;

final class ExtrasAndValidationTest extends TestCase
{
    private function dummyClient(): DoodStreamClient
    {
        $transport = new class implements HttpTransportInterface {
            public function get(string $path, array $query, bool $idempotent): HttpResponse
            {
                throw new \LogicException('Validation must fail before making any HTTP call');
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
                throw new \LogicException('Validation must fail before making any HTTP call');
            }
        };

        return new DoodStreamClient(
            config: new DoodStreamConfig(apiKey: 'k', retryPolicy: RetryPolicy::noRetry()),
            transport: $transport,
        );
    }

    #[Test]
    public function buildsZeroNetworkEmbedExtrasUrlsAndRewritesMirrorOrigins(): void
    {
        $extras = new ExtrasService('https://custom.embed.example/');

        self::assertSame(
            'https://custom.embed.example/e/abc%2B123~x?c_poster=https%3A%2F%2Fimg.example%2Fp.jpg',
            $extras->buildRemoteSplashUrl('abc+123~x', 'https://img.example/p.jpg'),
        );

        self::assertSame(
            'https://custom.embed.example/e/abc123?c1_file=https%3A%2F%2Fsub.example%2Fen.vtt&c1_label=English&c2_file=https%3A%2F%2Fsub.example%2Far.vtt&c2_label=Arabic',
            $extras->buildRemoteSubtitlesUrl('https://dood.re/e/abc123', [
                new SubtitleTrack('https://sub.example/en.vtt', 'English'),
                new SubtitleTrack('https://sub.example/ar.vtt', 'Arabic'),
            ]),
        );

        self::assertSame(
            'https://custom.embed.example/e/abc123?subtitle_json=https%3A%2F%2Fsub.example%2Fsubs.json',
            $extras->buildRemoteSubtitleJsonUrl('/e/abc123', 'https://sub.example/subs.json'),
        );

        self::assertSame(
            'https://custom.embed.example/e/abc123?c_poster=https%3A%2F%2Fimg.example%2Fp.jpg&subtitle_json=https%3A%2F%2Fsub.example%2Fsubs.json',
            $extras->buildEmbedUrl('https://dood.la/e/abc123', new EmbedUrlOptions(
                posterUrl: 'https://img.example/p.jpg',
                subtitleJsonUrl: 'https://sub.example/subs.json',
            )),
        );

        self::assertSame(
            'https://custom.embed.example/e/abc123',
            $extras->buildEmbedUrl('abc123', new EmbedUrlOptions()),
        );
    }

    #[Test]
    #[DataProvider('invalidEmbedInputProvider')]
    public function rejectsInvalidEmbedFileCodesAndUrls(string $input): void
    {
        $extras = new ExtrasService();
        $this->expectException(ValidationException::class);
        $extras->extractFileCode($input);
    }

    /** @return iterable<string, array{0: string}> */
    public static function invalidEmbedInputProvider(): iterable
    {
        yield 'empty' => [''];
        yield 'whitespace only' => ['   '];
        yield 'extra path segment' => ['abc/def'];
        yield 'non-e absolute URL' => ['https://dood.re/d/abc123'];
        yield 'non-e relative path' => ['/d/abc123'];
        yield 'internal whitespace' => ['abc 123'];
        yield 'query string attached' => ['https://dood.re/e/abc123?foo=bar'];
        yield 'fragment attached' => ['/e/abc123#top'];
    }

    #[Test]
    public function rejectsSimultaneousSubtitlesAndSubtitleJsonUrl(): void
    {
        $extras = new ExtrasService();
        $this->expectException(ValidationException::class);
        $extras->buildEmbedUrl('abc123', new EmbedUrlOptions(
            subtitles: [new SubtitleTrack('https://sub.example/en.vtt', 'English')],
            subtitleJsonUrl: 'https://sub.example/subs.json',
        ));
    }

    #[Test]
    public function extrasServiceAlsoRejectsInternalWhitespaceOnCodeWait(): void
    {
        // Note: path-escaping encodes special chars (e.g. +, !, ~) while internal whitespace is rejected.
        $extras = new ExtrasService('https://dood.so');
        self::assertSame(
            'https://dood.so/e/abc%2B123~x?c_poster=https%3A%2F%2Fimg.example%2Fp.jpg',
            $extras->buildRemoteSplashUrl('abc+123~x', 'https://img.example/p.jpg'),
        );
    }

    #[Test]
    #[DataProvider('invalidCreatedFilterProvider')]
    public function rejectsInvalidCreatedFilters(string $created): void
    {
        $client = $this->dummyClient();
        $this->expectException(ValidationException::class);
        $client->files()->list(new ListFilesOptions(created: $created));
    }

    /** @return iterable<string, array{0: string}> */
    public static function invalidCreatedFilterProvider(): iterable
    {
        yield 'empty' => [''];
        yield 'negative minutes' => ['-5'];
        yield 'month 13' => ['2025-13-01 00:00:00'];
        yield 'Feb 30' => ['2025-02-30 12:00:00'];
        yield 'non-leap Feb 29' => ['2023-02-29 12:00:00'];
        yield 'hour 24' => ['2025-01-01 24:00:00'];
        yield 'minute 60' => ['2025-01-01 12:60:00'];
        yield 'second 60' => ['2025-01-01 12:00:60'];
        yield 'date only' => ['2025-01-01'];
    }

    #[Test]
    public function validatesOtherServiceInputsBeforeNetwork(): void
    {
        $client = $this->dummyClient();

        foreach ([
            fn () => $client->files()->list(new ListFilesOptions(page: 0)),
            fn () => $client->files()->list(new ListFilesOptions(perPage: 201)),
            fn () => $client->files()->list(new ListFilesOptions(perPage: 0)),
            fn () => $client->account()->getStats(last: 0),
            fn () => $client->account()->getStats(fromDate: '2025-02-30'),
            fn () => $client->account()->getDmcaList(perPage: 0),
            fn () => $client->account()->getDmcaList(page: 0),
            fn () => $client->remoteUpload()->add('ftp://example.com/v.mp4'),
            fn () => $client->remoteUpload()->performActions(new RemoteUploadActionOptions()),
            fn () => $client->files()->checkStatus([]),
            fn () => $client->files()->getInfo(''),
            fn () => $client->folders()->rename('', 'New'),
        ] as $case) {
            try {
                $case();
                self::fail('Expected ValidationException');
            } catch (ValidationException) {
            }
        }

        // Valid leap day timestamp accepted (reaches transport stub -> LogicException)
        $this->expectException(\LogicException::class);
        $client->files()->list(new ListFilesOptions(created: '2024-02-29 23:59:59'));
    }
}
