using System.Net;
using System.Text;
using DoodStream.Sdk.Domain;

namespace DoodStream.Sdk.Tests;

public sealed class RetryAndRedactionTests
{
    private const string SecretKey = "SUPER_SECRET_DOOD_KEY_987654";

    [Fact]
    public async Task Http429_IsRetriedOnMutatingGet_AndHonorsRetryAfterSeconds()
    {
        var ct = TestContext.Current.CancellationToken;
        var clock = new FakeClock();
        var handler = StubHttpMessageHandler.Queue(
            _ => StubHttpMessageHandler.Json(
                Fixtures.Read("error_rate_limit_429_string_status.json"),
                HttpStatusCode.TooManyRequests,
                retryAfterDelta: TimeSpan.FromSeconds(2)),
            _ => StubHttpMessageHandler.Json(Fixtures.Read("folder_create.json")));

        var config = new DoodStreamConfig(SecretKey)
        {
            RetryPolicy = new RetryPolicy { MaxRetries = 3, BaseDelay = TimeSpan.FromMilliseconds(500), JitterFactor = 0 }
        };
        using var client = new DoodStreamClient(config, handler, clock);

        var created = await client.Folders.CreateAsync("RetryFolder", cancellationToken: ct);

        Assert.Equal("1234567", created.FolderId);
        Assert.Equal(2, handler.Requests.Count);
        Assert.Equal([TimeSpan.FromSeconds(2)], clock.Delays);
    }

    [Fact]
    public async Task Http429WithBodyStatus500_StillThrowsRateLimitExceptionAndRetries()
    {
        var ct = TestContext.Current.CancellationToken;
        var clock = new FakeClock();
        var handler = new StubHttpMessageHandler(_ =>
            StubHttpMessageHandler.Json(
                """{"msg":"Slow down","status":500}""",
                HttpStatusCode.TooManyRequests,
                retryAfterDelta: TimeSpan.FromSeconds(1)));

        var config = new DoodStreamConfig(SecretKey)
        {
            RetryPolicy = new RetryPolicy { MaxRetries = 1, BaseDelay = TimeSpan.FromMilliseconds(100), JitterFactor = 0 }
        };
        using var client = new DoodStreamClient(config, handler, clock);

        var ex = await Assert.ThrowsAsync<RateLimitException>(() => client.Account.GetInfoAsync(ct));
        Assert.Equal(429, ex.Status);
        Assert.Equal(2, handler.Requests.Count);
        Assert.Equal([TimeSpan.FromSeconds(1)], clock.Delays);
    }

    [Fact]
    public async Task ApiLevel429InsideHttp200_IsRetriedOnMutatingGet_AndHonorsHttpDateRetryAfter()
    {
        var ct = TestContext.Current.CancellationToken;
        var now = new DateTimeOffset(2027, 1, 1, 12, 0, 0, TimeSpan.Zero);
        var clock = new FakeClock(now);
        var handler = StubHttpMessageHandler.Queue(
            _ => StubHttpMessageHandler.Json(
                Fixtures.Read("error_rate_limit_429_string_status.json"),
                HttpStatusCode.OK,
                retryAfterDate: now.AddSeconds(3)),
            _ => StubHttpMessageHandler.Json(Fixtures.Read("remote_upload_actions.json")));

        var config = new DoodStreamConfig(SecretKey)
        {
            RetryPolicy = new RetryPolicy { MaxRetries = 2, BaseDelay = TimeSpan.FromMilliseconds(500), JitterFactor = 0 }
        };
        using var client = new DoodStreamClient(config, handler, clock);

        var result = await client.RemoteUpload.RestartErrorsAsync(ct);

        Assert.Equal(200, result.Status);
        Assert.Equal(2, handler.Requests.Count);
        Assert.Equal([TimeSpan.FromSeconds(3)], clock.Delays);
    }

    [Fact]
    public async Task Http503_IsRetriedOnIdempotentGet_WithExponentialBackoff()
    {
        var ct = TestContext.Current.CancellationToken;
        var clock = new FakeClock();
        var handler = StubHttpMessageHandler.Queue(
            _ => StubHttpMessageHandler.Text("Service Unavailable", HttpStatusCode.ServiceUnavailable),
            _ => StubHttpMessageHandler.Text("Service Unavailable", HttpStatusCode.ServiceUnavailable),
            _ => StubHttpMessageHandler.Json(Fixtures.Read("account_info.json")));

        var config = new DoodStreamConfig(SecretKey)
        {
            RetryPolicy = new RetryPolicy { MaxRetries = 3, BaseDelay = TimeSpan.FromMilliseconds(500), JitterFactor = 0 }
        };
        using var client = new DoodStreamClient(config, handler, clock);

        var info = await client.Account.GetInfoAsync(ct);

        Assert.Equal("email@test.com", info.Email);
        Assert.Equal(3, handler.Requests.Count);
        Assert.Equal([TimeSpan.FromMilliseconds(500), TimeSpan.FromMilliseconds(1000)], clock.Delays);
    }

    [Theory]
    [InlineData("folder/create")]
    [InlineData("folder/rename")]
    [InlineData("file/rename")]
    [InlineData("file/move")]
    [InlineData("file/clone")]
    [InlineData("upload/url")]
    [InlineData("urlupload/actions")]
    public async Task Http503_IsNotRetriedOnMutatingEndpoints(string endpoint)
    {
        var ct = TestContext.Current.CancellationToken;
        var clock = new FakeClock();
        var handler = new StubHttpMessageHandler(_ =>
            StubHttpMessageHandler.Json("""{"msg":"Service Unavailable","status":503}""", HttpStatusCode.ServiceUnavailable));

        var config = new DoodStreamConfig(SecretKey)
        {
            RetryPolicy = new RetryPolicy { MaxRetries = 3, BaseDelay = TimeSpan.FromMilliseconds(500), JitterFactor = 0 }
        };
        using var client = new DoodStreamClient(config, handler, clock);

        Task act = endpoint switch
        {
            "folder/create" => client.Folders.CreateAsync("n", cancellationToken: ct),
            "folder/rename" => client.Folders.RenameAsync("1", "n", ct),
            "file/rename" => client.Files.RenameAsync("abc", "n", ct),
            "file/move" => client.Files.MoveAsync("abc", "0", ct),
            "file/clone" => client.Upload.CloneFileAsync("abc", cancellationToken: ct),
            "upload/url" => client.RemoteUpload.AddAsync("https://example.com/a.mp4", cancellationToken: ct),
            "urlupload/actions" => client.RemoteUpload.RestartErrorsAsync(ct),
            _ => throw new ArgumentOutOfRangeException(nameof(endpoint))
        };

        var ex = await Assert.ThrowsAsync<ApiException>(() => act);
        Assert.Equal(503, ex.Status);
        Assert.Single(handler.Requests);
        Assert.Empty(clock.Delays);
    }

    [Fact]
    public async Task RateLimiterHook_IsInvokedOnEveryWireAttempt()
    {
        var ct = TestContext.Current.CancellationToken;
        var calls = 0;
        var clock = new FakeClock();
        var handler = StubHttpMessageHandler.Queue(
            _ => StubHttpMessageHandler.Json(Fixtures.Read("error_rate_limit_429_string_status.json"), HttpStatusCode.TooManyRequests),
            _ => StubHttpMessageHandler.Json(Fixtures.Read("account_info.json")));

        var config = new DoodStreamConfig(SecretKey)
        {
            RetryPolicy = new RetryPolicy { MaxRetries = 2, BaseDelay = TimeSpan.FromMilliseconds(10), JitterFactor = 0 },
            RateLimiter = _ =>
            {
                calls++;
                return Task.CompletedTask;
            }
        };
        using var client = new DoodStreamClient(config, handler, clock);

        _ = await client.Account.GetInfoAsync(ct);

        Assert.Equal(2, calls);
    }

    [Fact]
    public void ConfigToString_AndExceptionMessages_RedactApiKey()
    {
        var config = new DoodStreamConfig(SecretKey);
        var rendered = config.ToString();

        Assert.DoesNotContain(SecretKey, rendered);
        Assert.Contains("[REDACTED]", rendered);

        var urlLeak = $"Request failed for https://doodapi.co/api/account/info?key={SecretKey}&api_key={SecretKey}";
        var uploadLeak = $"POST https://node1.cloudatacdn.com/upload/01?{SecretKey} failed";

        Assert.DoesNotContain(SecretKey, new ApiException(500, urlLeak).Message);
        Assert.DoesNotContain(SecretKey, new AuthenticationException(urlLeak).Message);
        Assert.DoesNotContain(SecretKey, new RateLimitException(uploadLeak, TimeSpan.FromSeconds(1)).Message);
        Assert.DoesNotContain(SecretKey, new NotFoundException(urlLeak).Message);
        Assert.DoesNotContain(SecretKey, new NetworkException(uploadLeak).Message);
        Assert.DoesNotContain(SecretKey, new ValidationException($"bad api_key={SecretKey}").Message);

        var jsonApiEx = new ApiException(500, "{\"api_key\":\"other_secret\",\"key\":\"second_secret\"}");
        Assert.Equal("{\"api_key\":\"[REDACTED]\",\"key\":\"[REDACTED]\"}", jsonApiEx.Message);
        Assert.DoesNotContain("other_secret", jsonApiEx.ToString());
        Assert.DoesNotContain("second_secret", jsonApiEx.ToString());
    }

    [Fact]
    public async Task TransportException_ThrowsRedactedNetworkException()
    {
        var ct = TestContext.Current.CancellationToken;
        var handler = new StubHttpMessageHandler(_ =>
            throw new HttpRequestException($"Failed calling https://doodapi.co/api/account/info?key={SecretKey} and ?{SecretKey}"));
        using var client = new DoodStreamClient(new DoodStreamConfig(SecretKey) { RetryPolicy = RetryPolicy.None }, handler);

        var ex = await Assert.ThrowsAsync<NetworkException>(() => client.Account.GetInfoAsync(ct));
        Assert.DoesNotContain(SecretKey, ex.Message);
        Assert.DoesNotContain(SecretKey, ex.ToString());
        Assert.Contains("[REDACTED]", ex.Message);
    }

    [Fact]
    public async Task MalformedJsonWithSecretKey_DoesNotLeakInMessageOrToString()
    {
        var ct = TestContext.Current.CancellationToken;
        var handler = StubHttpMessageHandler.Queue(
            _ => StubHttpMessageHandler.Text($"{{\"api_key\":\"{SecretKey}\", invalid", HttpStatusCode.BadGateway, "application/json"),
            _ => StubHttpMessageHandler.Json($"{{\"msg\":\"oops {SecretKey}\",\"status\":\"not_a_number_{SecretKey}\"}}"));
        using var client = new DoodStreamClient(new DoodStreamConfig(SecretKey) { RetryPolicy = RetryPolicy.None }, handler);

        var nonJsonEx = await Assert.ThrowsAsync<ApiException>(() => client.Account.GetInfoAsync(ct));
        Assert.DoesNotContain(SecretKey, nonJsonEx.Message);
        Assert.DoesNotContain(SecretKey, nonJsonEx.ToString());
        Assert.DoesNotContain(SecretKey, nonJsonEx.RawBodySnippet ?? string.Empty);

        var badEnvelopeEx = await Assert.ThrowsAsync<ApiException>(() => client.Account.GetInfoAsync(ct));
        Assert.DoesNotContain(SecretKey, badEnvelopeEx.Message);
        Assert.DoesNotContain(SecretKey, badEnvelopeEx.ToString());
        Assert.DoesNotContain(SecretKey, badEnvelopeEx.RawBodySnippet ?? string.Empty);
    }

    [Fact]
    public async Task RequestTimeout_ThrowsNetworkException_WhileCallerCancelPropagates()
    {
        var testCt = TestContext.Current.CancellationToken;
        var slowHandler = new StubHttpMessageHandler(async (_, ct) =>
        {
            await Task.Delay(TimeSpan.FromSeconds(10), ct);
            return StubHttpMessageHandler.Json(Fixtures.Read("account_info.json"));
        });
        using var timeoutClient = new DoodStreamClient(
            new DoodStreamConfig(SecretKey) { Timeout = TimeSpan.FromMilliseconds(50), RetryPolicy = RetryPolicy.None },
            slowHandler);

        await Assert.ThrowsAsync<NetworkException>(() => timeoutClient.Account.GetInfoAsync(testCt));

        using var cts = new CancellationTokenSource(TimeSpan.FromMilliseconds(50));
        using var cancelClient = new DoodStreamClient(
            new DoodStreamConfig(SecretKey) { Timeout = TimeSpan.FromSeconds(30), RetryPolicy = RetryPolicy.None },
            slowHandler);

        await Assert.ThrowsAnyAsync<OperationCanceledException>(() => cancelClient.Account.GetInfoAsync(cts.Token));
    }

    [Fact]
    public async Task UploadRetry_ReusesSameUploadServer_AndRedactsKeyInError()
    {
        var ct = TestContext.Current.CancellationToken;
        var clock = new FakeClock();
        var handler = StubHttpMessageHandler.Queue(
            _ => StubHttpMessageHandler.Json(Fixtures.Read("upload_server.json")),
            _ => StubHttpMessageHandler.Json(
                $$"""{"msg":"Too Many Requests for https://xxx.cloudatacdn.com/upload/01?{{SecretKey}}","status":"429"}""",
                HttpStatusCode.TooManyRequests),
            _ => StubHttpMessageHandler.Json(
                $$"""{"msg":"Too Many Requests","status":"429"}""",
                HttpStatusCode.TooManyRequests));

        var config = new DoodStreamConfig(SecretKey)
        {
            RetryPolicy = new RetryPolicy { MaxRetries = 1, BaseDelay = TimeSpan.FromMilliseconds(100), JitterFactor = 0 }
        };
        using var client = new DoodStreamClient(config, handler, clock);

        var ex = await Assert.ThrowsAsync<RateLimitException>(() =>
            client.Upload.UploadFileAsync(() => new MemoryStream(Encoding.UTF8.GetBytes("abc")), "a.mp4", cancellationToken: ct));

        Assert.DoesNotContain(SecretKey, ex.Message);
        Assert.Equal(3, handler.Requests.Count);
        Assert.Equal("/api/upload/server", handler.Requests[0].Uri.AbsolutePath);
        Assert.Equal($"https://xxx.cloudatacdn.com/upload/01?{SecretKey}", handler.Requests[1].Uri.ToString());
        Assert.Equal($"https://xxx.cloudatacdn.com/upload/01?{SecretKey}", handler.Requests[2].Uri.ToString());
    }

    [Fact]
    public async Task RetryingHttpTransport_AppliesJitterAndCapsAtMaxDelay()
    {
        var ct = TestContext.Current.CancellationToken;
        var clock = new FakeClock();
        var inner = new StubHttpMessageHandler(_ =>
            StubHttpMessageHandler.Json(Fixtures.Read("error_rate_limit_429_string_status.json"), HttpStatusCode.TooManyRequests));
        var config = new DoodStreamConfig(SecretKey)
        {
            RetryPolicy = new RetryPolicy
            {
                MaxRetries = 2,
                BaseDelay = TimeSpan.FromMilliseconds(500),
                MaxDelay = TimeSpan.FromMilliseconds(900),
                JitterFactor = 0.2
            }
        };
        using var httpClient = new HttpClient(inner, disposeHandler: false);
        using var httpTransport = new Infrastructure.HttpDoodStreamTransport(httpClient, config, clock, ownsHttpClient: false);
        using var retrying = new Infrastructure.RetryingHttpTransport(httpTransport, config.RetryPolicy, clock, nextRandom: () => 0.5);

        _ = await retrying.GetAsync("/account/info", null, isIdempotent: true, ct);

        // Attempt 0: 500ms * (1 + 0.5 * 0.2) = 550ms; Attempt 1: 1000ms * 1.1 = 1100ms capped to 900ms.
        Assert.Equal([TimeSpan.FromMilliseconds(550), TimeSpan.FromMilliseconds(900)], clock.Delays);
    }
}
