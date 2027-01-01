namespace DoodStream.Sdk.Domain;

/// <summary>
/// Retry configuration controlling exponential backoff, jitter, and retry attempts.
/// </summary>
public sealed record RetryPolicy
{
    /// <summary>
    /// Gets the default retry policy (3 retries, 500 ms base delay, 30 s max delay, 0.2 jitter factor).
    /// </summary>
    public static RetryPolicy Default { get; } = new();

    /// <summary>
    /// Gets a policy that disables automatic retries.
    /// </summary>
    public static RetryPolicy None { get; } = new() { MaxRetries = 0 };

    /// <summary>
    /// Gets the maximum number of retry attempts after the initial request.
    /// </summary>
    public int MaxRetries { get; init; } = 3;

    /// <summary>
    /// Gets the initial delay before the first retry attempt.
    /// </summary>
    public TimeSpan BaseDelay { get; init; } = TimeSpan.FromMilliseconds(500);

    /// <summary>
    /// Gets the maximum backoff delay between retry attempts.
    /// </summary>
    public TimeSpan MaxDelay { get; init; } = TimeSpan.FromSeconds(30);

    /// <summary>
    /// Gets the multiplicative jitter factor in the range <c>[0, 1]</c>.
    /// </summary>
    public double JitterFactor { get; init; } = 0.2;

    internal void Validate()
    {
        if (MaxRetries < 0)
        {
            throw new ValidationException("RetryPolicy.MaxRetries must be non-negative.");
        }

        if (BaseDelay < TimeSpan.Zero)
        {
            throw new ValidationException("RetryPolicy.BaseDelay must be non-negative.");
        }

        if (MaxDelay < TimeSpan.Zero)
        {
            throw new ValidationException("RetryPolicy.MaxDelay must be non-negative.");
        }

        if (double.IsNaN(JitterFactor) || JitterFactor < 0 || JitterFactor > 1)
        {
            throw new ValidationException("RetryPolicy.JitterFactor must be between 0 and 1.");
        }
    }
}
