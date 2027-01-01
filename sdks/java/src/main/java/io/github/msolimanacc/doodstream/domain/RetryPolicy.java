package io.github.msolimanacc.doodstream.domain;

import java.time.Duration;
import java.util.Objects;

/**
 * Configures retry behavior for HTTP 429 and transient 5xx responses on idempotent GETs.
 */
public record RetryPolicy(int maxRetries, Duration baseDelay, Duration maxDelay, double jitterFactor) {

    public static final int DEFAULT_MAX_RETRIES = 3;
    public static final Duration DEFAULT_BASE_DELAY = Duration.ofMillis(500);
    public static final Duration DEFAULT_MAX_DELAY = Duration.ofSeconds(30);
    public static final double DEFAULT_JITTER_FACTOR = 0.2;

    public static final RetryPolicy DEFAULT = new RetryPolicy(
            DEFAULT_MAX_RETRIES,
            DEFAULT_BASE_DELAY,
            DEFAULT_MAX_DELAY,
            DEFAULT_JITTER_FACTOR
    );

    public static final RetryPolicy NO_RETRY = new RetryPolicy(0, Duration.ZERO, Duration.ZERO, 0.0);

    public RetryPolicy {
        if (maxRetries < 0) {
            throw new IllegalArgumentException("maxRetries must be >= 0");
        }
        Objects.requireNonNull(baseDelay, "baseDelay must not be null");
        Objects.requireNonNull(maxDelay, "maxDelay must not be null");
        if (baseDelay.isNegative()) {
            throw new IllegalArgumentException("baseDelay must not be negative");
        }
        if (maxDelay.isNegative()) {
            throw new IllegalArgumentException("maxDelay must not be negative");
        }
        if (!Double.isFinite(jitterFactor) || jitterFactor < 0.0) {
            throw new IllegalArgumentException("jitterFactor must be a finite number >= 0");
        }
    }
}
