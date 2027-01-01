<?php

declare(strict_types=1);

namespace DoodStream\Sdk\Tests;

use DoodStream\Sdk\Domain\ApiException;
use DoodStream\Sdk\Domain\DoodStreamConfig;
use DoodStream\Sdk\Domain\HttpResponse;
use DoodStream\Sdk\Domain\HttpTransportInterface;
use DoodStream\Sdk\Domain\RateLimiterInterface;
use DoodStream\Sdk\Domain\RateLimitException;
use DoodStream\Sdk\Domain\RetryPolicy;
use DoodStream\Sdk\Domain\SleeperInterface;
use DoodStream\Sdk\Domain\TransportException;
use DoodStream\Sdk\DoodStreamClient;
use DoodStream\Sdk\Infrastructure\ApiKeyRedactor;
use DoodStream\Sdk\Infrastructure\Psr18HttpTransport;
use DoodStream\Sdk\Infrastructure\RetryingHttpTransport;
use GuzzleHttp\Psr7\Response;
use PHPUnit\Framework\Attributes\DataProvider;
use PHPUnit\Framework\Attributes\Test;
use PHPUnit\Framework\TestCase;
use Psr\Http\Client\ClientExceptionInterface;
use Psr\Http\Client\ClientInterface;
use Psr\Http\Message\RequestInterface;
use Psr\Http\Message\ResponseInterface;

final class RetryAndRedactionTest extends TestCase
{
    private const API_KEY = 'super_secret_dood_key_9876543210';

    /** @return iterable<string, array{0: string, 1: callable(DoodStreamClient): mixed}> */
    public static function readGetOperationsProvider(): iterable
    {
        yield 'account/info' => ['account/info', fn (DoodStreamClient $c) => $c->account()->getInfo()];
        yield 'account/stats' => ['account/stats', fn (DoodStreamClient $c) => $c->account()->getStats()];
        yield 'dmca/list' => ['dmca/list', fn (DoodStreamClient $c) => $c->account()->getDmcaList()];
        yield 'upload/server' => ['upload/server', fn (DoodStreamClient $c) => $c->upload()->getServer()];
        yield 'urlupload/list' => ['urlupload/list', fn (DoodStreamClient $c) => $c->remoteUpload()->list()];
        yield 'urlupload/status' => ['urlupload/status', fn (DoodStreamClient $c) => $c->remoteUpload()->getStatus('abc')];
        yield 'urlupload/slots' => ['urlupload/slots', fn (DoodStreamClient $c) => $c->remoteUpload()->getSlots()];
        yield 'folder/list' => ['folder/list', fn (DoodStreamClient $c) => $c->folders()->list()];
        yield 'file/list' => ['file/list', fn (DoodStreamClient $c) => $c->files()->list()];
        yield 'file/check' => ['file/check', fn (DoodStreamClient $c) => $c->files()->checkStatus('abc')];
        yield 'file/info' => ['file/info', fn (DoodStreamClient $c) => $c->files()->getInfo('abc')];
        yield 'file/image' => ['file/image', fn (DoodStreamClient $c) => $c->files()->getImages('abc')];
        yield 'search/videos' => ['search/videos', fn (DoodStreamClient $c) => $c->files()->search('abc')];
    }

    /** @return iterable<string, array{0: string, 1: callable(DoodStreamClient): mixed}> */
    public static function mutatingGetOperationsProvider(): iterable
    {
        yield 'folder/create' => ['folder/create', fn (DoodStreamClient $c) => $c->folders()->create('New')];
        yield 'folder/rename' => ['folder/rename', fn (DoodStreamClient $c) => $c->folders()->rename('1', 'Renamed')];
        yield 'file/rename' => ['file/rename', fn (DoodStreamClient $c) => $c->files()->rename('abc', 'Title')];
        yield 'file/move' => ['file/move', fn (DoodStreamClient $c) => $c->files()->move('abc', '0')];
        yield 'file/clone' => ['file/clone', fn (DoodStreamClient $c) => $c->upload()->cloneFile('abc')];
        yield 'upload/url' => ['upload/url', fn (DoodStreamClient $c) => $c->remoteUpload()->add('https://example.com/v.mp4')];
        yield 'urlupload/actions' => ['urlupload/actions', fn (DoodStreamClient $c) => $c->remoteUpload()->restartErrors()];
    }

    #[Test]
    #[DataProvider('readGetOperationsProvider')]
    public function retries503OnAll13IdempotentReadGets(string $name, callable $invoke): void
    {
        $calls = 0;
        $sleeps = [];
        $inner = new class ($calls) implements HttpTransportInterface {
            public function __construct(private int &$calls) {}

            public function get(string $path, array $query, bool $idempotent): HttpResponse
            {
                $this->calls++;
                return new HttpResponse(503, '{"msg":"Unavailable","status":503}');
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
                throw new \LogicException('Unused');
            }
        };

        $sleeper = new class ($sleeps) implements SleeperInterface {
            /** @param list<int> $sleeps */
            public function __construct(private array &$sleeps) {}
            public function sleepMs(int $milliseconds): void { $this->sleeps[] = $milliseconds; }
        };

        $config = new DoodStreamConfig(
            apiKey: self::API_KEY,
            retryPolicy: new RetryPolicy(maxRetries: 2, baseDelayMs: 10, maxDelayMs: 1000, jitterFactor: 0.0),
        );
        $transport = new RetryingHttpTransport($inner, $config->retryPolicy, $sleeper, null, self::API_KEY);
        $client = new DoodStreamClient(config: $config, transport: $transport);

        try {
            $invoke($client);
            self::fail("Expected ApiException for {$name}");
        } catch (ApiException $e) {
            self::assertSame(503, $e->httpStatus);
        }

        self::assertSame(3, $calls, "Expected 1 initial + 2 retries for idempotent GET {$name}");
        self::assertSame([10, 20], $sleeps);
    }

    #[Test]
    #[DataProvider('mutatingGetOperationsProvider')]
    public function neverRetries503OnAnyOfThe7MutatingGets(string $name, callable $invoke): void
    {
        $calls = 0;
        $inner = new class ($calls) implements HttpTransportInterface {
            public function __construct(private int &$calls) {}

            public function get(string $path, array $query, bool $idempotent): HttpResponse
            {
                $this->calls++;
                return new HttpResponse(503, '{"msg":"Unavailable","status":503}');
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
                throw new \LogicException('Unused');
            }
        };

        $config = new DoodStreamConfig(
            apiKey: self::API_KEY,
            retryPolicy: new RetryPolicy(maxRetries: 3, baseDelayMs: 10, maxDelayMs: 1000, jitterFactor: 0.0),
        );
        $sleeper = new class implements SleeperInterface {
            public function sleepMs(int $milliseconds): void {}
        };
        $transport = new RetryingHttpTransport($inner, $config->retryPolicy, $sleeper, null, self::API_KEY);
        $client = new DoodStreamClient(config: $config, transport: $transport);

        try {
            $invoke($client);
            self::fail("Expected ApiException for mutating GET {$name}");
        } catch (ApiException $e) {
            self::assertSame(503, $e->httpStatus);
        }

        self::assertSame(1, $calls, "Mutating GET {$name} must NEVER retry on 503");
    }

    #[Test]
    #[DataProvider('mutatingGetOperationsProvider')]
    public function retries429OnMutatingGetsIncludingNon2xxBody429(string $name, callable $invoke): void
    {
        $calls = 0;
        $inner = new class ($calls) implements HttpTransportInterface {
            public function __construct(private int &$calls) {}

            public function get(string $path, array $query, bool $idempotent): HttpResponse
            {
                $this->calls++;
                if ($this->calls === 1) {
                    // Non-2xx response whose envelope status is allowlisted 429
                    return new HttpResponse(503, '{"msg":"Too Many Requests","status":"429"}');
                }
                if ($this->calls === 2) {
                    return new HttpResponse(200, '{"msg":"Too Many Requests","status":"429"}');
                }
                return new HttpResponse(429, '{"msg":"Error","status":500}');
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
                throw new \LogicException('Unused');
            }
        };

        $config = new DoodStreamConfig(
            apiKey: self::API_KEY,
            retryPolicy: new RetryPolicy(maxRetries: 2, baseDelayMs: 5, maxDelayMs: 100, jitterFactor: 0.0),
        );
        $sleeper = new class implements SleeperInterface {
            public function sleepMs(int $milliseconds): void {}
        };
        $transport = new RetryingHttpTransport($inner, $config->retryPolicy, $sleeper, null, self::API_KEY);
        $client = new DoodStreamClient(config: $config, transport: $transport);

        try {
            $invoke($client);
            self::fail("Expected RateLimitException for {$name}");
        } catch (RateLimitException $e) {
            self::assertSame(429, $e->httpStatus);
        }

        self::assertSame(3, $calls, "Expected 429 retry on {$name}");
    }

    #[Test]
    #[DataProvider('badRetryAfterProvider')]
    public function guardsRetryAfterAgainstNaNInfAndOverflow(string $headerValue, int $expectedSleepMs): void
    {
        $calls = 0;
        $sleeps = [];
        $inner = new class ($calls, $headerValue) implements HttpTransportInterface {
            public function __construct(private int &$calls, private readonly string $headerValue) {}

            public function get(string $path, array $query, bool $idempotent): HttpResponse
            {
                $this->calls++;
                if ($this->calls === 1) {
                    return new HttpResponse(
                        429,
                        '{"msg":"Too Many Requests","status":"429"}',
                        ['Retry-After' => [$this->headerValue]],
                    );
                }
                return new HttpResponse(200, '{"msg":"OK","status":200,"result":"https://cdn.example/upload/01"}');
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
                throw new \LogicException('Unused');
            }
        };

        $sleeper = new class ($sleeps) implements SleeperInterface {
            /** @param list<int> $sleeps */
            public function __construct(private array &$sleeps) {}
            public function sleepMs(int $milliseconds): void { $this->sleeps[] = $milliseconds; }
        };

        $policy = new RetryPolicy(maxRetries: 1, baseDelayMs: 50, maxDelayMs: 5000, jitterFactor: 0.0);
        $transport = new RetryingHttpTransport($inner, $policy, $sleeper, null, self::API_KEY);
        $resp = $transport->get('/upload/server', [], true);

        self::assertSame(200, $resp->statusCode);
        self::assertSame([$expectedSleepMs], $sleeps);
    }

    /** @return iterable<string, array{0: string, 1: int}> */
    public static function badRetryAfterProvider(): iterable
    {
        yield 'NaN falls back' => ['NaN', 50];
        yield 'Inf falls back' => ['Inf', 50];
        yield '-Inf falls back' => ['-Inf', 50];
        yield 'negative falls back' => ['-10', 50];
        yield 'garbage falls back' => ['soon', 50];
        yield 'huge float caps to maxDelayMs' => ['1e308', 5000];
        yield 'huge int caps to maxDelayMs' => ['99999999999999999999', 5000];
        yield 'valid seconds honored' => ['2', 2000];
        yield 'past HTTP-date sleeps 0' => ['Wed, 21 Oct 2015 07:28:00 GMT', 0];
    }

    #[Test]
    public function invokesRateLimiterOncePerAttemptInsideRetryingTransport(): void
    {
        $acquires = 0;
        $limiter = new class ($acquires) implements RateLimiterInterface {
            public function __construct(private int &$acquires) {}
            public function acquire(): void { $this->acquires++; }
        };

        $httpCalls = 0;
        $psrClient = new class ($httpCalls) implements ClientInterface {
            public function __construct(private int &$httpCalls) {}

            public function sendRequest(RequestInterface $request): ResponseInterface
            {
                $this->httpCalls++;
                if ($this->httpCalls === 1) {
                    return new Response(429, [], '{"msg":"Too Many Requests","status":"429"}');
                }
                return new Response(200, [], '{"msg":"OK","status":200,"result":"https://cdn.example/upload/01"}');
            }
        };

        $sleeper = new class implements SleeperInterface {
            public function sleepMs(int $milliseconds): void {}
        };

        $config = new DoodStreamConfig(
            apiKey: self::API_KEY,
            retryPolicy: new RetryPolicy(maxRetries: 2, baseDelayMs: 1, maxDelayMs: 100, jitterFactor: 0.0),
            rateLimiter: $limiter,
        );

        $client = new DoodStreamClient(config: $config, httpClient: $psrClient, sleeper: $sleeper);
        $server = $client->upload()->getServer();

        self::assertSame('https://cdn.example/upload/01', $server);
        self::assertSame(2, $httpCalls);
        self::assertSame(2, $acquires, 'RateLimiter must be acquired exactly once per attempt');
    }

    #[Test]
    public function redactsApiKeyEverywhereAndNeverAttachesRawPreviousException(): void
    {
        $key = self::API_KEY;
        $config = new DoodStreamConfig(apiKey: $key, retryPolicy: RetryPolicy::noRetry());

        self::assertStringNotContainsString($key, print_r($config, true));
        self::assertStringNotContainsString($key, (string) $config);
        self::assertSame('[REDACTED]', $config->__debugInfo()['apiKey']);

        $client = new DoodStreamClient(config: $config);
        self::assertStringNotContainsString($key, print_r($client, true));
        self::assertStringNotContainsString($key, (string) $client);

        // Redaction patterns: query param, bare ?{key} preserving &, JSON preserving closing quote
        $raw = "GET https://doodapi.co/api/account/info?key={$key}&foo=1 "
            . "POST https://cdn.example/upload/01?{$key}&node=1 "
            . 'body={"api_key":"' . $key . '","key":"other_secret","ok":true}';
        $redacted = ApiKeyRedactor::redact($raw, $key);
        self::assertStringNotContainsString($key, $redacted);
        self::assertStringNotContainsString('other_secret', $redacted);
        self::assertStringContainsString('?key=[REDACTED]&foo=1', $redacted);
        self::assertStringContainsString('?[REDACTED]&node=1', $redacted);
        self::assertStringContainsString('"api_key":"[REDACTED]"', $redacted);
        self::assertStringContainsString('"key":"[REDACTED]"', $redacted);

        // Redact BEFORE truncating so a prefix of the key never leaks
        $prefix = substr($key, 0, 8);
        $long = str_repeat('x', 10) . $key . str_repeat('y', 100);
        $snippet = ApiKeyRedactor::redactAndTruncate($long, $key, 20);
        self::assertStringNotContainsString($prefix, $snippet);
        self::assertStringContainsString('[REDACTED]', $snippet);

        // PSR-18 client exception containing key must be wrapped in redacted TransportException with null previous
        $failingClient = new class ($key) implements ClientInterface {
            public function __construct(private readonly string $key) {}
            public function sendRequest(RequestInterface $request): ResponseInterface
            {
                throw new class ("cURL error for https://doodapi.co/api/account/info?key={$this->key}") extends \RuntimeException implements ClientExceptionInterface {};
            }
        };

        $transport = new Psr18HttpTransport($config, $failingClient);
        try {
            $transport->get('/account/info', [], true);
            self::fail('Expected TransportException');
        } catch (TransportException $e) {
            self::assertNull($e->getPrevious(), 'Raw transport exception must NEVER be attached as previous');
            self::assertStringNotContainsString($key, $e->getMessage());
            self::assertStringNotContainsString($key, (string) $e);
            self::assertStringNotContainsString($key, print_r($e, true));
        }
    }

    #[Test]
    #[DataProvider('retryAfterHeaderExceptionProvider')]
    public function guardsRateLimitExceptionRetryAfterSecondsAgainstOverflow(string $headerValue, ?int $expectedSeconds): void
    {
        $config = new DoodStreamConfig(apiKey: self::API_KEY, retryPolicy: RetryPolicy::noRetry());
        $psrClient = new class ($headerValue) implements ClientInterface {
            public function __construct(private readonly string $headerValue) {}

            public function sendRequest(RequestInterface $request): ResponseInterface
            {
                return new Response(
                    429,
                    ['Retry-After' => $this->headerValue],
                    '{"msg":"Too Many Requests","status":"429"}',
                );
            }
        };
        $client = new DoodStreamClient(config: $config, httpClient: $psrClient);

        try {
            $client->account()->getInfo();
            self::fail('Expected RateLimitException');
        } catch (RateLimitException $e) {
            self::assertSame($expectedSeconds, $e->retryAfterSeconds);
        }
    }

    /** @return iterable<string, array{0: string, 1: int|null}> */
    public static function retryAfterHeaderExceptionProvider(): iterable
    {
        yield 'PHP_INT_MAX overflows float and returns null' => ['9223372036854775807', null];
        yield 'PHP_INT_MAX + 1 returns null' => ['9223372036854775808', null];
        yield 'huge float returns null' => ['1e308', null];
        yield 'NaN returns null' => ['NaN', null];
        yield 'Inf returns null' => ['Inf', null];
        yield '-Inf returns null' => ['-Inf', null];
        yield 'negative returns null' => ['-3', null];
        yield 'valid seconds' => ['7', 7];
        yield 'past HTTP-date returns 0' => ['Wed, 21 Oct 2015 07:28:00 GMT', 0];
    }

    #[Test]
    public function parsesFutureHttpDateRetryAfterOnRateLimitException(): void
    {
        $futureDate = gmdate('D, d M Y H:i:s', time() + 120) . ' GMT';
        $config = new DoodStreamConfig(apiKey: self::API_KEY, retryPolicy: RetryPolicy::noRetry());
        $psrClient = new class ($futureDate) implements ClientInterface {
            public function __construct(private readonly string $futureDate) {}

            public function sendRequest(RequestInterface $request): ResponseInterface
            {
                return new Response(
                    429,
                    ['Retry-After' => $this->futureDate],
                    '{"msg":"Too Many Requests","status":"429"}',
                );
            }
        };
        $client = new DoodStreamClient(config: $config, httpClient: $psrClient);

        try {
            $client->account()->getInfo();
            self::fail('Expected RateLimitException');
        } catch (RateLimitException $e) {
            self::assertNotNull($e->retryAfterSeconds);
            self::assertGreaterThan(100, $e->retryAfterSeconds);
            self::assertLessThanOrEqual(125, $e->retryAfterSeconds);
        }
    }

    #[Test]
    public function redactsApiKeyInServicesAndRetryingTransportDebugInfoAndMarksSensitiveParameter(): void
    {
        $key = self::API_KEY;
        $config = new DoodStreamConfig(apiKey: $key, retryPolicy: RetryPolicy::noRetry());
        $client = new DoodStreamClient(config: $config);

        $services = [
            $client->account(),
            $client->upload(),
            $client->remoteUpload(),
            $client->folders(),
            $client->files(),
        ];

        $sleeper = new class implements SleeperInterface {
            public function sleepMs(int $milliseconds): void {}
        };
        $retrying = new RetryingHttpTransport(
            new Psr18HttpTransport($config),
            $config->retryPolicy,
            $sleeper,
            null,
            $key,
        );

        foreach ([...$services, $retrying] as $instance) {
            $debug = $instance->__debugInfo();
            self::assertSame('[REDACTED]', $debug['apiKey'], $instance::class . ' must redact apiKey in __debugInfo()');
            self::assertStringNotContainsString($key, print_r($instance, true), $instance::class . ' must not leak apiKey in print_r()');

            ob_start();
            var_dump($instance);
            $dumped = (string) ob_get_clean();
            self::assertStringNotContainsString($key, $dumped, $instance::class . ' must not leak apiKey in var_dump()');

            $ctor = new \ReflectionMethod($instance, '__construct');
            $found = false;
            foreach ($ctor->getParameters() as $param) {
                if ($param->getName() === 'apiKey') {
                    self::assertNotEmpty(
                        $param->getAttributes(\SensitiveParameter::class),
                        $instance::class . '::__construct($apiKey) must carry #[\SensitiveParameter]',
                    );
                    $found = true;
                }
            }
            self::assertTrue($found, $instance::class . ' constructor must declare $apiKey');
        }

        $configCtor = new \ReflectionMethod(DoodStreamConfig::class, '__construct');
        $configKeyParam = $configCtor->getParameters()[0];
        self::assertSame('apiKey', $configKeyParam->getName());
        self::assertNotEmpty($configKeyParam->getAttributes(\SensitiveParameter::class));
    }
}
