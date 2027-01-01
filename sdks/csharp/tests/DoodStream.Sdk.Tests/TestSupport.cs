using System.Net;
using System.Text;
using DoodStream.Sdk.Domain;

namespace DoodStream.Sdk.Tests;

internal static class Fixtures
{
    private static readonly Lazy<string> FixtureDirectoryLazy = new(ResolveFixtureDirectory);

    public static string DirectoryPath => FixtureDirectoryLazy.Value;

    public static string Read(string fileName)
    {
        var path = Path.Combine(DirectoryPath, fileName);
        if (!File.Exists(path))
        {
            throw new FileNotFoundException($"Fixture file not found: {path}", path);
        }

        return File.ReadAllText(path, Encoding.UTF8);
    }

    private static string ResolveFixtureDirectory()
    {
        var current = new DirectoryInfo(AppContext.BaseDirectory);
        while (current is not null)
        {
            var candidate = Path.Combine(current.FullName, "spec", "fixtures");
            if (Directory.Exists(candidate))
            {
                return candidate;
            }

            current = current.Parent;
        }

        throw new DirectoryNotFoundException(
            $"Could not locate spec/fixtures walking upward from '{AppContext.BaseDirectory}'.");
    }
}

internal sealed record RecordedRequest(
    HttpMethod Method,
    Uri Uri,
    string? Body,
    string? ContentType,
    IReadOnlyList<string>? UserAgents);

internal sealed class StubHttpMessageHandler : HttpMessageHandler
{
    private readonly Func<HttpRequestMessage, CancellationToken, Task<HttpResponseMessage>> _responder;
    private readonly List<RecordedRequest> _requests = [];
    private readonly object _lock = new();

    public StubHttpMessageHandler(Func<HttpRequestMessage, CancellationToken, Task<HttpResponseMessage>> responder)
    {
        _responder = responder;
    }

    public StubHttpMessageHandler(Func<HttpRequestMessage, HttpResponseMessage> responder)
        : this((req, _) => Task.FromResult(responder(req)))
    {
    }

    public IReadOnlyList<RecordedRequest> Requests
    {
        get
        {
            lock (_lock)
            {
                return _requests.ToArray();
            }
        }
    }

    protected override async Task<HttpResponseMessage> SendAsync(
        HttpRequestMessage request,
        CancellationToken cancellationToken)
    {
        string? body = null;
        string? contentType = null;
        if (request.Content is not null)
        {
            contentType = request.Content.Headers.ContentType?.ToString();
            body = await request.Content.ReadAsStringAsync(cancellationToken).ConfigureAwait(false);
        }

        var userAgents = request.Headers.UserAgent.Count > 0
            ? request.Headers.UserAgent.Select(static x => x.ToString()).ToArray()
            : null;

        lock (_lock)
        {
            _requests.Add(new RecordedRequest(request.Method, request.RequestUri!, body, contentType, userAgents));
        }

        return await _responder(request, cancellationToken).ConfigureAwait(false);
    }

    public static HttpResponseMessage Json(string body, HttpStatusCode statusCode = HttpStatusCode.OK, TimeSpan? retryAfterDelta = null, DateTimeOffset? retryAfterDate = null)
    {
        var response = new HttpResponseMessage(statusCode)
        {
            Content = new StringContent(body, Encoding.UTF8, "application/json")
        };

        if (retryAfterDelta.HasValue)
        {
            response.Headers.RetryAfter = new System.Net.Http.Headers.RetryConditionHeaderValue(retryAfterDelta.Value);
        }
        else if (retryAfterDate.HasValue)
        {
            response.Headers.RetryAfter = new System.Net.Http.Headers.RetryConditionHeaderValue(retryAfterDate.Value);
        }

        return response;
    }

    public static HttpResponseMessage Text(string body, HttpStatusCode statusCode = HttpStatusCode.OK, string mediaType = "text/html")
    {
        return new HttpResponseMessage(statusCode)
        {
            Content = new StringContent(body, Encoding.UTF8, mediaType)
        };
    }

    public static StubHttpMessageHandler Queue(params Func<HttpRequestMessage, HttpResponseMessage>[] responses)
    {
        var queue = new Queue<Func<HttpRequestMessage, HttpResponseMessage>>(responses);
        return new StubHttpMessageHandler(req =>
        {
            if (queue.Count == 0)
            {
                throw new InvalidOperationException($"Unexpected extra request: {req.Method} {req.RequestUri}");
            }

            return queue.Dequeue()(req);
        });
    }
}

internal sealed class FakeClock : IClock
{
    private readonly List<TimeSpan> _delays = [];

    public FakeClock(DateTimeOffset? utcNow = null)
    {
        UtcNow = utcNow ?? new DateTimeOffset(2027, 1, 1, 12, 0, 0, TimeSpan.Zero);
    }

    public DateTimeOffset UtcNow { get; set; }

    public IReadOnlyList<TimeSpan> Delays => _delays;

    public Task DelayAsync(TimeSpan delay, CancellationToken cancellationToken = default)
    {
        cancellationToken.ThrowIfCancellationRequested();
        _delays.Add(delay);
        UtcNow = UtcNow.Add(delay);
        return Task.CompletedTask;
    }
}

internal sealed class NonSeekableCountingStream : Stream
{
    private readonly byte[] _data;
    private int _position;

    public NonSeekableCountingStream(byte[] data)
    {
        _data = data;
    }

    public int ReadCalls { get; private set; }
    public int TotalBytesRead { get; private set; }
    public bool WasDisposed { get; private set; }

    public override bool CanRead => true;
    public override bool CanSeek => false;
    public override bool CanWrite => false;
    public override long Length => throw new NotSupportedException();
    public override long Position
    {
        get => throw new NotSupportedException();
        set => throw new NotSupportedException();
    }

    public override void Flush() { }

    public override int Read(byte[] buffer, int offset, int count)
    {
        ReadCalls++;
        var remaining = _data.Length - _position;
        if (remaining <= 0)
        {
            return 0;
        }

        var toCopy = Math.Min(remaining, count);
        Array.Copy(_data, _position, buffer, offset, toCopy);
        _position += toCopy;
        TotalBytesRead += toCopy;
        return toCopy;
    }

    public override ValueTask<int> ReadAsync(Memory<byte> buffer, CancellationToken cancellationToken = default)
    {
        ReadCalls++;
        var remaining = _data.Length - _position;
        if (remaining <= 0)
        {
            return ValueTask.FromResult(0);
        }

        var toCopy = Math.Min(remaining, buffer.Length);
        _data.AsSpan(_position, toCopy).CopyTo(buffer.Span);
        _position += toCopy;
        TotalBytesRead += toCopy;
        return ValueTask.FromResult(toCopy);
    }

    public override long Seek(long offset, SeekOrigin origin) => throw new NotSupportedException();
    public override void SetLength(long value) => throw new NotSupportedException();
    public override void Write(byte[] buffer, int offset, int count) => throw new NotSupportedException();

    protected override void Dispose(bool disposing)
    {
        WasDisposed = true;
        base.Dispose(disposing);
    }
}
