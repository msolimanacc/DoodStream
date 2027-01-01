using System.Net.Http.Headers;
using System.Text;
using DoodStream.Sdk.Domain;

namespace DoodStream.Sdk.Infrastructure;

internal sealed class HttpDoodStreamTransport : IHttpTransport, IDisposable
{
    private readonly HttpClient _httpClient;
    private readonly DoodStreamConfig _config;
    private readonly IClock _clock;
    private readonly bool _ownsHttpClient;

    public HttpDoodStreamTransport(
        HttpClient httpClient,
        DoodStreamConfig config,
        IClock clock,
        bool ownsHttpClient)
    {
        _httpClient = httpClient;
        _config = config;
        _clock = clock;
        _ownsHttpClient = ownsHttpClient;
    }

    public async Task<DoodStreamHttpResponse> GetAsync(
        string path,
        IReadOnlyDictionary<string, string>? query,
        bool isIdempotent,
        CancellationToken cancellationToken = default)
    {
        var url = BuildApiUrl(path, query);
        using var request = new HttpRequestMessage(HttpMethod.Get, url);
        ApplyUserAgent(request);

        return await SendWithTimeoutAsync(request, _config.Timeout, cancellationToken).ConfigureAwait(false);
    }

    public async Task<DoodStreamHttpResponse> PostMultipartAsync(
        string absoluteUrl,
        IReadOnlyDictionary<string, string> fields,
        MultipartFilePart filePart,
        CancellationToken cancellationToken = default)
    {
        var uploadUrl = AppendUploadApiKey(absoluteUrl, _config.ApiKey);
        using var form = new MultipartFormDataContent();
        form.Add(new StringContent(_config.ApiKey, Encoding.UTF8), "api_key");

        foreach (var (key, value) in fields)
        {
            if (string.Equals(key, "api_key", StringComparison.Ordinal))
            {
                continue;
            }

            form.Add(new StringContent(value, Encoding.UTF8), key);
        }

        var rawStream = filePart.OpenStream();
        try
        {
            var streamToSend = filePart.IsReplayable ? rawStream : new NonClosingStream(rawStream);
            var fileContent = new StreamContent(streamToSend);
            if (!string.IsNullOrWhiteSpace(filePart.ContentType) &&
                MediaTypeHeaderValue.TryParse(filePart.ContentType, out var mediaType))
            {
                fileContent.Headers.ContentType = mediaType;
            }

            form.Add(fileContent, "file", filePart.FileName);
        }
        catch
        {
            if (filePart.IsReplayable)
            {
                rawStream.Dispose();
            }

            throw;
        }

        using var request = new HttpRequestMessage(HttpMethod.Post, uploadUrl)
        {
            Content = form
        };
        ApplyUserAgent(request);

        return await SendWithTimeoutAsync(request, _config.UploadTimeout, cancellationToken).ConfigureAwait(false);
    }

    public void Dispose()
    {
        if (_ownsHttpClient)
        {
            _httpClient.Dispose();
        }
    }

    private string BuildApiUrl(string path, IReadOnlyDictionary<string, string>? query)
    {
        var baseUrl = _config.GetNormalizedBaseUrl();
        var normalizedPath = path.StartsWith('/') ? path : "/" + path;
        var sb = new StringBuilder();
        sb.Append(baseUrl);
        sb.Append(normalizedPath);
        sb.Append("?key=");
        sb.Append(Uri.EscapeDataString(_config.ApiKey));

        if (query is not null)
        {
            foreach (var (key, value) in query)
            {
                if (string.Equals(key, "key", StringComparison.Ordinal))
                {
                    continue;
                }

                sb.Append('&');
                sb.Append(Uri.EscapeDataString(key));
                sb.Append('=');
                sb.Append(Uri.EscapeDataString(value));
            }
        }

        return sb.ToString();
    }

    private static string AppendUploadApiKey(string uploadServerUrl, string apiKey)
    {
        var separator = uploadServerUrl.Contains('?', StringComparison.Ordinal) ? '&' : '?';
        return $"{uploadServerUrl}{separator}{Uri.EscapeDataString(apiKey)}";
    }

    private void ApplyUserAgent(HttpRequestMessage request)
    {
        if (!string.IsNullOrWhiteSpace(_config.UserAgent))
        {
            request.Headers.UserAgent.TryParseAdd(_config.UserAgent);
        }
    }

    private async Task<DoodStreamHttpResponse> SendWithTimeoutAsync(
        HttpRequestMessage request,
        TimeSpan timeout,
        CancellationToken cancellationToken)
    {
        if (_config.RateLimiter is not null)
        {
            await _config.RateLimiter(cancellationToken).ConfigureAwait(false);
        }

        using var timeoutCts = CancellationTokenSource.CreateLinkedTokenSource(cancellationToken);
        timeoutCts.CancelAfter(timeout);

        try
        {
            using var response = await _httpClient.SendAsync(
                request,
                HttpCompletionOption.ResponseContentRead,
                timeoutCts.Token).ConfigureAwait(false);

            var body = await response.Content.ReadAsStringAsync(timeoutCts.Token).ConfigureAwait(false);
            var retryAfter = ParseRetryAfter(response.Headers.RetryAfter);
            return new DoodStreamHttpResponse((int)response.StatusCode, body, retryAfter);
        }
        catch (OperationCanceledException ex) when (!cancellationToken.IsCancellationRequested)
        {
            var msg = ApiKeyRedactor.Redact($"Request timed out after {timeout} ({ex.GetType().Name}): {ex.Message}", _config.ApiKey);
            throw new NetworkException(msg);
        }
        catch (HttpRequestException ex)
        {
            var msg = ApiKeyRedactor.Redact($"HTTP transport failure ({ex.GetType().Name}): {ex.Message}", _config.ApiKey);
            throw new NetworkException(msg);
        }
    }

    private TimeSpan? ParseRetryAfter(RetryConditionHeaderValue? retryAfter)
    {
        if (retryAfter is null)
        {
            return null;
        }

        if (retryAfter.Delta is { } delta)
        {
            return delta < TimeSpan.Zero ? TimeSpan.Zero : delta;
        }

        if (retryAfter.Date is { } date)
        {
            var remaining = date - _clock.UtcNow;
            return remaining < TimeSpan.Zero ? TimeSpan.Zero : remaining;
        }

        return null;
    }

    private sealed class NonClosingStream : Stream
    {
        private readonly Stream _inner;

        public NonClosingStream(Stream inner) => _inner = inner;

        public override bool CanRead => _inner.CanRead;
        public override bool CanSeek => _inner.CanSeek;
        public override bool CanWrite => false;
        public override long Length => _inner.Length;
        public override long Position
        {
            get => _inner.Position;
            set => _inner.Position = value;
        }

        public override void Flush() => _inner.Flush();
        public override Task FlushAsync(CancellationToken cancellationToken) => _inner.FlushAsync(cancellationToken);
        public override int Read(byte[] buffer, int offset, int count) => _inner.Read(buffer, offset, count);
        public override Task<int> ReadAsync(byte[] buffer, int offset, int count, CancellationToken cancellationToken) =>
            _inner.ReadAsync(buffer, offset, count, cancellationToken);
        public override ValueTask<int> ReadAsync(Memory<byte> buffer, CancellationToken cancellationToken = default) =>
            _inner.ReadAsync(buffer, cancellationToken);
        public override long Seek(long offset, SeekOrigin origin) => _inner.Seek(offset, origin);
        public override void SetLength(long value) => throw new NotSupportedException();
        public override void Write(byte[] buffer, int offset, int count) => throw new NotSupportedException();

        protected override void Dispose(bool disposing)
        {
            // Caller retains ownership of single-use streams passed to UploadFileAsync/UploadToServerAsync.
        }
    }
}
