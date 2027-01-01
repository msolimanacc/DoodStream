using System.Net;
using System.Text;
using DoodStream.Sdk.Domain;

namespace DoodStream.Sdk.Tests;

public sealed class UploadStreamingTests
{
    private const string SecretKey = "upload_secret_key_xyz";

    [Fact]
    public async Task UploadFileAsync_FromFilePath_StreamsMultipartAndRetries429ReusingServer()
    {
        var ct = TestContext.Current.CancellationToken;
        var tempFile = Path.Combine(Path.GetTempPath(), $"doodstream_test_{Guid.NewGuid():N}.mp4");
        await File.WriteAllBytesAsync(tempFile, Encoding.UTF8.GetBytes("fake-mp4-binary-payload"), ct);
        try
        {
            var clock = new FakeClock();
            var handler = StubHttpMessageHandler.Queue(
                _ => StubHttpMessageHandler.Json(Fixtures.Read("upload_server.json")),
                _ => StubHttpMessageHandler.Json(Fixtures.Read("error_rate_limit_429_string_status.json"), HttpStatusCode.TooManyRequests),
                _ => StubHttpMessageHandler.Json(Fixtures.Read("upload_local_file.json")));

            var config = new DoodStreamConfig(SecretKey)
            {
                RetryPolicy = new RetryPolicy { MaxRetries = 2, BaseDelay = TimeSpan.FromMilliseconds(250), JitterFactor = 0 }
            };
            using var client = new DoodStreamClient(config, handler, clock);

            var uploaded = await client.Upload.UploadFileAsync(tempFile, folderId: "55", cancellationToken: ct);

            Assert.Equal(3, handler.Requests.Count);
            Assert.Equal(HttpMethod.Get, handler.Requests[0].Method);
            Assert.Equal("/api/upload/server", handler.Requests[0].Uri.AbsolutePath);

            var post = handler.Requests[2];
            Assert.Equal(HttpMethod.Post, post.Method);
            Assert.Equal($"https://xxx.cloudatacdn.com/upload/01?{SecretKey}", post.Uri.ToString());
            Assert.StartsWith("multipart/form-data", post.ContentType);
            Assert.NotNull(post.Body);
            Assert.Contains("name=\"api_key\"", post.Body!.Replace("name=api_key", "name=\"api_key\""));
            Assert.Contains(SecretKey, post.Body);
            Assert.Contains("name=\"fld_id\"", post.Body.Replace("name=fld_id", "name=\"fld_id\""));
            Assert.Contains("55", post.Body);
            Assert.Contains(Path.GetFileName(tempFile), post.Body);
            Assert.Contains("fake-mp4-binary-payload", post.Body);

            var item = Assert.Single(uploaded);
            Assert.Equal("xxx", item.FileCode);
            Assert.Equal(123456L, item.Size);
            Assert.Equal(123456L, item.Length);
            Assert.True(item.CanPlay);
            Assert.Equal("https://dood.to/d/zzz", item.ProtectedDownload);
            Assert.Equal("https://dood.to/e/yyy", item.ProtectedEmbed);
            Assert.Equal([TimeSpan.FromMilliseconds(250)], clock.Delays);
        }
        finally
        {
            if (File.Exists(tempFile))
            {
                File.Delete(tempFile);
            }
        }
    }

    [Fact]
    public async Task UploadFileAsync_NonSeekableStream_IsNotRetriedOn429_AndNotDisposedOrBuffered()
    {
        var ct = TestContext.Current.CancellationToken;
        var clock = new FakeClock();
        var handler = StubHttpMessageHandler.Queue(
            _ => StubHttpMessageHandler.Json(Fixtures.Read("upload_server.json")),
            _ => StubHttpMessageHandler.Json(Fixtures.Read("error_rate_limit_429_string_status.json"), HttpStatusCode.TooManyRequests));

        var config = new DoodStreamConfig(SecretKey)
        {
            RetryPolicy = new RetryPolicy { MaxRetries = 3, BaseDelay = TimeSpan.FromMilliseconds(500), JitterFactor = 0 }
        };
        using var client = new DoodStreamClient(config, handler, clock);
        using var stream = new NonSeekableCountingStream(Encoding.UTF8.GetBytes("streaming-data-12345"));

        await Assert.ThrowsAsync<RateLimitException>(() =>
            client.Upload.UploadFileAsync(stream, "streamed.mp4", cancellationToken: ct));

        Assert.Equal(2, handler.Requests.Count);
        Assert.Empty(clock.Delays);
        Assert.Equal(20, stream.TotalBytesRead);
        Assert.False(stream.WasDisposed);
    }

    [Fact]
    public async Task UploadFileAsync_StreamFactory_IsRetriedOn429_ReusingUploadServer()
    {
        var ct = TestContext.Current.CancellationToken;
        var factoryCalls = 0;
        var clock = new FakeClock();
        var handler = StubHttpMessageHandler.Queue(
            _ => StubHttpMessageHandler.Json(Fixtures.Read("upload_server.json")),
            _ => StubHttpMessageHandler.Json(Fixtures.Read("error_rate_limit_429_string_status.json"), HttpStatusCode.TooManyRequests),
            _ => StubHttpMessageHandler.Json(Fixtures.Read("upload_local_file.json")));

        var config = new DoodStreamConfig(SecretKey)
        {
            RetryPolicy = new RetryPolicy { MaxRetries = 2, BaseDelay = TimeSpan.FromMilliseconds(100), JitterFactor = 0 }
        };
        using var client = new DoodStreamClient(config, handler, clock);

        var result = await client.Upload.UploadFileAsync(
            () =>
            {
                factoryCalls++;
                return new MemoryStream(Encoding.UTF8.GetBytes("factory-bytes"));
            },
            "factory.mp4",
            cancellationToken: ct);

        Assert.Equal(2, factoryCalls);
        Assert.Equal(3, handler.Requests.Count);
        Assert.Single(result);
        Assert.Equal([TimeSpan.FromMilliseconds(100)], clock.Delays);
    }

    [Fact]
    public async Task UploadToServerAsync_Http503_IsNotRetriedEvenWithReplayableSource()
    {
        var ct = TestContext.Current.CancellationToken;
        var factoryCalls = 0;
        var clock = new FakeClock();
        var handler = new StubHttpMessageHandler(_ =>
            StubHttpMessageHandler.Text("Down", HttpStatusCode.ServiceUnavailable));

        var config = new DoodStreamConfig(SecretKey)
        {
            RetryPolicy = new RetryPolicy { MaxRetries = 3, BaseDelay = TimeSpan.FromMilliseconds(500), JitterFactor = 0 }
        };
        using var client = new DoodStreamClient(config, handler, clock);

        var ex = await Assert.ThrowsAsync<ApiException>(() =>
            client.Upload.UploadToServerAsync(
                "https://xxx.cloudatacdn.com/upload/01",
                () =>
                {
                    factoryCalls++;
                    return new MemoryStream(Encoding.UTF8.GetBytes("data"));
                },
                "test.mp4",
                cancellationToken: ct));

        Assert.Equal(503, ex.Status);
        Assert.Equal(1, factoryCalls);
        Assert.Single(handler.Requests);
        Assert.Empty(clock.Delays);
    }
}
