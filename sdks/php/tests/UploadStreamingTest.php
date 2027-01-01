<?php

declare(strict_types=1);

namespace DoodStream\Sdk\Tests;

use DoodStream\Sdk\Domain\ApiException;
use DoodStream\Sdk\Domain\DoodStreamConfig;
use DoodStream\Sdk\Domain\RateLimitException;
use DoodStream\Sdk\Domain\RetryPolicy;
use DoodStream\Sdk\Domain\SleeperInterface;
use DoodStream\Sdk\DoodStreamClient;
use DoodStream\Sdk\Infrastructure\MultipartStreamBuilder;
use DoodStream\Sdk\Infrastructure\Psr18HttpTransport;
use GuzzleHttp\Psr7\HttpFactory;
use GuzzleHttp\Psr7\NoSeekStream;
use GuzzleHttp\Psr7\Response;
use GuzzleHttp\Psr7\Utils;
use PHPUnit\Framework\Attributes\Test;
use PHPUnit\Framework\TestCase;
use Psr\Http\Client\ClientInterface;
use Psr\Http\Message\RequestInterface;
use Psr\Http\Message\ResponseInterface;

final class UploadStreamingTest extends TestCase
{
    private const API_KEY = 'upload_secret_key_555';
    public const UPLOAD_OK = '{"msg":"OK","server_time":"2017-08-11 04:30:07","status":200,"result":[{"download_url":"https://dood.to/d/xxx","single_img":"https://img.doodcdn.io/snaps/xxx.jpg","status":200,"filecode":"xxx","splash_img":"https://img.doodcdn.io/splash/xxx.jpg","canplay":1,"size":"11","length":"5","uploaded":"2017-08-11 04:30:07","protected_embed":"https://dood.to/e/yyy","protected_dl":"https://dood.to/d/zzz","title":"video"}]}';

    #[Test]
    public function nonSeekableStreamIsNeverBufferedOrRetriedOn429(): void
    {
        $calls = 0;
        $capturedBody = '';
        $psrClient = new class ($calls, $capturedBody) implements ClientInterface {
            public function __construct(private int &$calls, private string &$capturedBody) {}

            public function sendRequest(RequestInterface $request): ResponseInterface
            {
                $this->calls++;
                $this->capturedBody = $request->getBody()->getContents();
                return new Response(429, [], '{"msg":"Too Many Requests","status":"429"}');
            }
        };

        $sleeper = new class implements SleeperInterface {
            public function sleepMs(int $milliseconds): void {}
        };

        $config = new DoodStreamConfig(
            apiKey: self::API_KEY,
            retryPolicy: new RetryPolicy(maxRetries: 3, baseDelayMs: 1, maxDelayMs: 10, jitterFactor: 0.0),
        );
        $client = new DoodStreamClient(config: $config, httpClient: $psrClient, sleeper: $sleeper);

        $nonSeekable = new NoSeekStream(Utils::streamFor('streamed-payload'));
        self::assertFalse($nonSeekable->isSeekable());

        try {
            $client->upload()->uploadLocalFile(
                'https://cdn.example/upload/01',
                $nonSeekable,
                'clip.mp4',
                folderId: '42',
            );
            self::fail('Expected RateLimitException');
        } catch (RateLimitException) {
        }

        self::assertSame(1, $calls, 'Non-seekable stream must NEVER be retried');
        self::assertStringContainsString('streamed-payload', $capturedBody);
        self::assertStringContainsString('name="api_key"', $capturedBody);
        self::assertStringContainsString('name="fld_id"', $capturedBody);
    }

    #[Test]
    public function nonSeekableResourceIsNeverRetriedOn503(): void
    {
        $calls = 0;
        $psrClient = new class ($calls) implements ClientInterface {
            public function __construct(private int &$calls) {}

            public function sendRequest(RequestInterface $request): ResponseInterface
            {
                $this->calls++;
                $request->getBody()->getContents();
                return new Response(503, [], '{"msg":"Unavailable","status":503}');
            }
        };

        $sockets = stream_socket_pair(STREAM_PF_UNIX, STREAM_SOCK_STREAM, STREAM_IPPROTO_IP);
        self::assertIsArray($sockets);
        fwrite($sockets[1], 'pipe-bytes');
        fclose($sockets[1]);

        $config = new DoodStreamConfig(
            apiKey: self::API_KEY,
            retryPolicy: new RetryPolicy(maxRetries: 3, baseDelayMs: 1, maxDelayMs: 10, jitterFactor: 0.0),
        );
        $client = new DoodStreamClient(config: $config, httpClient: $psrClient);

        try {
            $client->upload()->uploadLocalFile('https://cdn.example/upload/01', $sockets[0], 'pipe.mp4');
            self::fail('Expected ApiException');
        } catch (ApiException $e) {
            self::assertSame(503, $e->httpStatus);
        } finally {
            if (is_resource($sockets[0])) {
                fclose($sockets[0]);
            }
        }

        self::assertSame(1, $calls);
    }

    #[Test]
    public function uploadFileFromPathReusesUploadServerUrlOn429RetryAndNeverRetries503(): void
    {
        $tmpFile = tempnam(sys_get_temp_dir(), 'dood_upload_test_');
        self::assertIsString($tmpFile);
        file_put_contents($tmpFile, 'hello-video');

        try {
            $requests = [];
            $psrClient = new class ($requests) implements ClientInterface {
                /** @var list<array{method: string, uri: string, body: string}> */
                public array $log = [];

                /** @param list<array{method: string, uri: string, body: string}> $requests */
                public function __construct(private array &$requests) {}

                public function sendRequest(RequestInterface $request): ResponseInterface
                {
                    $body = $request->getBody()->getContents();
                    $entry = [
                        'method' => $request->getMethod(),
                        'uri' => (string) $request->getUri(),
                        'body' => $body,
                    ];
                    $this->requests[] = $entry;
                    $this->log[] = $entry;

                    if ($request->getMethod() === 'GET') {
                        return new Response(200, [], '{"msg":"OK","status":200,"result":"https://node9.cloudatacdn.com/upload/09"}');
                    }
                    if (count($this->requests) === 2) {
                        return new Response(429, [], '{"msg":"Too Many Requests","status":"429"}');
                    }
                    return new Response(200, [], UploadStreamingTest::UPLOAD_OK);
                }
            };

            $sleeper = new class implements SleeperInterface {
                public function sleepMs(int $milliseconds): void {}
            };

            $config = new DoodStreamConfig(
                apiKey: self::API_KEY,
                retryPolicy: new RetryPolicy(maxRetries: 2, baseDelayMs: 1, maxDelayMs: 10, jitterFactor: 0.0),
            );
            $client = new DoodStreamClient(config: $config, httpClient: $psrClient, sleeper: $sleeper);

            $uploaded = $client->upload()->uploadFileFromPath($tmpFile, folderId: '7');
            self::assertSame('xxx', $uploaded->fileCode);

            // 1 GET /upload/server + 2 POSTs to the exact same uploadServerUrl
            self::assertCount(3, $requests);
            self::assertSame('GET', $requests[0]['method']);
            self::assertSame('POST', $requests[1]['method']);
            self::assertSame('POST', $requests[2]['method']);
            self::assertSame('https://node9.cloudatacdn.com/upload/09?' . self::API_KEY, $requests[1]['uri']);
            self::assertSame($requests[1]['uri'], $requests[2]['uri']);
            self::assertStringContainsString('hello-video', $requests[1]['body']);
            self::assertStringContainsString('hello-video', $requests[2]['body']);
        } finally {
            @unlink($tmpFile);
        }
    }

    #[Test]
    public function callableStreamFactoryRetriesOn429AndDoesNotRetryOn503(): void
    {
        $factoryCalls = 0;
        $httpCalls = 0;

        $psrClient = new class ($httpCalls) implements ClientInterface {
            public function __construct(private int &$httpCalls) {}

            public function sendRequest(RequestInterface $request): ResponseInterface
            {
                $this->httpCalls++;
                $request->getBody()->getContents();
                return $this->httpCalls === 1
                    ? new Response(429, [], '{"msg":"Too Many Requests","status":"429"}')
                    : new Response(503, [], '{"msg":"Bad Gateway","status":503}');
            }
        };

        $sleeper = new class implements SleeperInterface {
            public function sleepMs(int $milliseconds): void {}
        };

        $config = new DoodStreamConfig(
            apiKey: self::API_KEY,
            retryPolicy: new RetryPolicy(maxRetries: 3, baseDelayMs: 1, maxDelayMs: 10, jitterFactor: 0.0),
        );
        $client = new DoodStreamClient(config: $config, httpClient: $psrClient, sleeper: $sleeper);

        try {
            $client->upload()->uploadLocalFile(
                'https://cdn.example/upload/01',
                function () use (&$factoryCalls) {
                    $factoryCalls++;
                    return new NoSeekStream(Utils::streamFor("attempt-{$factoryCalls}"));
                },
                'factory.mp4',
            );
            self::fail('Expected ApiException for 503');
        } catch (ApiException $e) {
            self::assertSame(503, $e->httpStatus);
        }

        self::assertSame(2, $factoryCalls);
        self::assertSame(2, $httpCalls);
    }

    #[Test]
    public function escapesBackslashBeforeQuoteAndSanitizesControlCharsInMultipart(): void
    {
        self::assertSame(
            'foo\\\\\\"bar.mp4',
            MultipartStreamBuilder::escapeFilename("foo\\\"bar\r\n.mp4"),
        );

        $built = MultipartStreamBuilder::build(
            fields: ['api_key' => "abc\r\nX-Injected: evil", 'fld_id' => "12\r\n34"],
            fileFieldName: 'file',
            fileStream: Utils::streamFor('data'),
            filename: "a\\b\"c\r\n.mp4",
            contentType: "video/mp4\r\nX-Bad: 1\x00\x7f",
            streamFactory: new HttpFactory(),
            boundary: 'testboundary',
        );

        $body = $built['stream']->getContents();
        self::assertStringContainsString('filename="a\\\\b\\"c.mp4"', $body);
        self::assertStringContainsString("Content-Type: video/mp4X-Bad: 1\r\n", $body);
        self::assertStringNotContainsString("\x00", $body);
        self::assertStringNotContainsString("\x7f", $body);
        self::assertStringContainsString("abcX-Injected: evil\r\n", $body);
        self::assertStringContainsString("1234\r\n", $body);
    }

    #[Test]
    public function defaultUploadGuzzleClientDisablesRedirects(): void
    {
        $config = new DoodStreamConfig(apiKey: self::API_KEY);
        $transport = new Psr18HttpTransport($config);

        $ref = new \ReflectionProperty($transport, 'uploadHttpClient');
        $uploadClient = $ref->getValue($transport);
        self::assertIsObject($uploadClient);
        self::assertTrue(method_exists($uploadClient, 'getConfig'));
        self::assertFalse($uploadClient->getConfig('allow_redirects'));
        self::assertFalse($uploadClient->getConfig('http_errors'));
    }

    #[Test]
    public function seekableStreamSurvivesRequestBodyCloseOn429Retry(): void
    {
        $calls = 0;
        $bodies = [];
        $psrClient = new class ($calls, $bodies) implements ClientInterface {
            /** @param list<string> $bodies */
            public function __construct(private int &$calls, private array &$bodies) {}

            public function sendRequest(RequestInterface $request): ResponseInterface
            {
                $this->calls++;
                $this->bodies[] = $request->getBody()->getContents();
                if ($this->calls === 1) {
                    // Simulate PSR-18 client closing the request body (AppendStream::close()) after 429.
                    $request->getBody()->close();
                    return new Response(429, [], '{"msg":"Too Many Requests","status":"429"}');
                }
                return new Response(200, [], UploadStreamingTest::UPLOAD_OK);
            }
        };

        $sleeper = new class implements SleeperInterface {
            public function sleepMs(int $milliseconds): void {}
        };

        $config = new DoodStreamConfig(
            apiKey: self::API_KEY,
            retryPolicy: new RetryPolicy(maxRetries: 2, baseDelayMs: 1, maxDelayMs: 10, jitterFactor: 0.0),
        );
        $client = new DoodStreamClient(config: $config, httpClient: $psrClient, sleeper: $sleeper);

        $stream = Utils::streamFor('retryable-stream-payload');
        $uploaded = $client->upload()->uploadLocalFile('https://cdn.example/upload/01', $stream, 'retry.mp4');

        self::assertSame('xxx', $uploaded->fileCode);
        self::assertSame(2, $calls);
        self::assertStringContainsString('retryable-stream-payload', $bodies[0]);
        self::assertStringContainsString('retryable-stream-payload', $bodies[1]);
        self::assertTrue($stream->isSeekable());
        $stream->close();
    }

    #[Test]
    public function seekableResourceSurvivesRequestBodyCloseOn429Retry(): void
    {
        $calls = 0;
        $bodies = [];
        $psrClient = new class ($calls, $bodies) implements ClientInterface {
            /** @param list<string> $bodies */
            public function __construct(private int &$calls, private array &$bodies) {}

            public function sendRequest(RequestInterface $request): ResponseInterface
            {
                $this->calls++;
                $this->bodies[] = $request->getBody()->getContents();
                if ($this->calls === 1) {
                    $request->getBody()->close();
                    return new Response(429, [], '{"msg":"Too Many Requests","status":"429"}');
                }
                return new Response(200, [], UploadStreamingTest::UPLOAD_OK);
            }
        };

        $sleeper = new class implements SleeperInterface {
            public function sleepMs(int $milliseconds): void {}
        };

        $config = new DoodStreamConfig(
            apiKey: self::API_KEY,
            retryPolicy: new RetryPolicy(maxRetries: 2, baseDelayMs: 1, maxDelayMs: 10, jitterFactor: 0.0),
        );
        $client = new DoodStreamClient(config: $config, httpClient: $psrClient, sleeper: $sleeper);

        $resource = fopen('php://temp', 'r+b');
        self::assertIsResource($resource);
        fwrite($resource, 'retryable-resource-payload');
        rewind($resource);

        try {
            $uploaded = $client->upload()->uploadLocalFile('https://cdn.example/upload/01', $resource, 'res.mp4');
            self::assertSame('xxx', $uploaded->fileCode);
            self::assertSame(2, $calls);
            self::assertStringContainsString('retryable-resource-payload', $bodies[0]);
            self::assertStringContainsString('retryable-resource-payload', $bodies[1]);
            self::assertTrue(is_resource($resource), 'Caller resource must remain open after attempt-0 close()');
        } finally {
            if (is_resource($resource)) {
                fclose($resource);
            }
        }
    }
}
