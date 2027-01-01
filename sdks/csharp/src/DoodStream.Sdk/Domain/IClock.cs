namespace DoodStream.Sdk.Domain;

/// <summary>
/// Abstraction for clock and delay operations to support deterministic retry testing.
/// </summary>
public interface IClock
{
    /// <summary>
    /// Gets the current UTC date and time.
    /// </summary>
    DateTimeOffset UtcNow { get; }

    /// <summary>
    /// Delays asynchronously for the specified duration.
    /// </summary>
    Task DelayAsync(TimeSpan delay, CancellationToken cancellationToken = default);
}

internal sealed class SystemClock : IClock
{
    public static SystemClock Instance { get; } = new();

    private SystemClock()
    {
    }

    public DateTimeOffset UtcNow => DateTimeOffset.UtcNow;

    public Task DelayAsync(TimeSpan delay, CancellationToken cancellationToken = default) =>
        Task.Delay(delay, cancellationToken);
}
