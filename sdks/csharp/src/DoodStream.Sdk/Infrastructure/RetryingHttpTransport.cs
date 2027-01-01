using DoodStream.Sdk.Domain;

namespace DoodStream.Sdk.Infrastructure;

internal sealed class RetryingHttpTransport : IHttpTransport, IDisposable
{
    private readonly IHttpTransport _inner;
    private readonly RetryPolicy _policy;
    private readonly IClock _clock;
    private readonly Func<double> _nextRandom;

    public RetryingHttpTransport(
        IHttpTransport inner,
        RetryPolicy policy,
        IClock clock,
        Func<double>? nextRandom = null)
    {
        _inner = inner;
        _policy = policy;
        _clock = clock;
        _nextRandom = nextRandom ?? (() => Random.Shared.NextDouble());
    }

    public async Task<DoodStreamHttpResponse> GetAsync(
        string path,
        IReadOnlyDictionary<string, string>? query,
        bool isIdempotent,
        CancellationToken cancellationToken = default)
    {
        for (var attempt = 0; ; attempt++)
        {
            var response = await _inner.GetAsync(path, query, isIdempotent, cancellationToken).ConfigureAwait(false);
            if (attempt >= _policy.MaxRetries || !ShouldRetryGet(response, isIdempotent))
            {
                return response;
            }

            var delay = ComputeDelay(attempt, response.RetryAfter);
            await _clock.DelayAsync(delay, cancellationToken).ConfigureAwait(false);
        }
    }

    public async Task<DoodStreamHttpResponse> PostMultipartAsync(
        string absoluteUrl,
        IReadOnlyDictionary<string, string> fields,
        MultipartFilePart filePart,
        CancellationToken cancellationToken = default)
    {
        for (var attempt = 0; ; attempt++)
        {
            var response = await _inner.PostMultipartAsync(absoluteUrl, fields, filePart, cancellationToken).ConfigureAwait(false);
            if (attempt >= _policy.MaxRetries || !filePart.IsReplayable || !IsRateLimited(response))
            {
                return response;
            }

            var delay = ComputeDelay(attempt, response.RetryAfter);
            await _clock.DelayAsync(delay, cancellationToken).ConfigureAwait(false);
        }
    }

    public void Dispose()
    {
        if (_inner is IDisposable disposable)
        {
            disposable.Dispose();
        }
    }

    private static bool ShouldRetryGet(DoodStreamHttpResponse response, bool isIdempotent)
    {
        if (IsRateLimited(response))
        {
            return true;
        }

        if (!isIdempotent)
        {
            return false;
        }

        if (response.StatusCode is >= 500 and <= 599)
        {
            return true;
        }

        var envelopeStatus = DoodStreamJson.TryReadEnvelopeStatus(response.Body);
        return envelopeStatus is >= 500 and <= 599;
    }

    private static bool IsRateLimited(DoodStreamHttpResponse response)
    {
        if (response.StatusCode == 429)
        {
            return true;
        }

        return DoodStreamJson.TryReadEnvelopeStatus(response.Body) == 429;
    }

    private TimeSpan ComputeDelay(int attempt, TimeSpan? retryAfter)
    {
        if (retryAfter.HasValue)
        {
            return retryAfter.Value < TimeSpan.Zero ? TimeSpan.Zero : retryAfter.Value;
        }

        if (_policy.BaseDelay <= TimeSpan.Zero)
        {
            return TimeSpan.Zero;
        }

        var expMs = _policy.BaseDelay.TotalMilliseconds * Math.Pow(2, attempt);
        var jitter = _policy.JitterFactor > 0 ? 1.0 + (_nextRandom() * _policy.JitterFactor) : 1.0;
        var delayMs = Math.Min(expMs * jitter, _policy.MaxDelay.TotalMilliseconds);
        return TimeSpan.FromMilliseconds(Math.Max(0, delayMs));
    }
}
