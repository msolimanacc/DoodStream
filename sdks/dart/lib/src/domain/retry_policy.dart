/// Retry and backoff policy configuration for DoodStream HTTP requests.
class RetryPolicy {
  const RetryPolicy({
    this.maxRetries = 3,
    this.baseDelay = const Duration(milliseconds: 500),
    this.maxDelay = const Duration(seconds: 30),
    this.maxRetryAfter = const Duration(hours: 1),
    this.jitterFactor = 0.25,
  })  : assert(maxRetries >= 0, 'maxRetries must be >= 0'),
        assert(jitterFactor >= 0.0 && jitterFactor <= 1.0, 'jitterFactor must be between 0.0 and 1.0');

  /// Maximum number of retry attempts after the initial request.
  final int maxRetries;

  /// Initial exponential backoff delay before jitter.
  final Duration baseDelay;

  /// Upper bound for computed exponential backoff delays.
  final Duration maxDelay;

  /// Upper bound enforced on parsed `Retry-After` delays and surfaced on `RateLimitException`.
  final Duration maxRetryAfter;

  /// Multiplicative jitter ratio in `[0.0, 1.0]` applied to exponential backoff.
  final double jitterFactor;

  @override
  String toString() => 'RetryPolicy(maxRetries: $maxRetries, baseDelay: $baseDelay, '
      'maxDelay: $maxDelay, maxRetryAfter: $maxRetryAfter, jitterFactor: $jitterFactor)';
}
