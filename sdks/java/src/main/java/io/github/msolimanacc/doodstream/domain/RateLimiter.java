package io.github.msolimanacc.doodstream.domain;

import java.util.concurrent.locks.LockSupport;

/**
 * Optional client-side rate-limiter hook (disabled by default).
 */
@FunctionalInterface
public interface RateLimiter {

    /**
     * Blocks until a single request permit is available.
     */
    void acquire();

    /**
     * Creates a thread-safe fixed-interval rate limiter (for example, {@code fixedRate(10.0)} for 10 req/s).
     */
    static RateLimiter fixedRate(double requestsPerSecond) {
        if (!Double.isFinite(requestsPerSecond) || requestsPerSecond <= 0.0) {
            throw new IllegalArgumentException("requestsPerSecond must be a finite number > 0");
        }
        final long intervalNanos = Math.max(1L, Math.round(1_000_000_000.0 / requestsPerSecond));
        final Object lock = new Object();
        final boolean[] initialized = new boolean[]{false};
        final long[] nextAllowedNanos = new long[]{0L};
        return () -> {
            long waitNanos;
            synchronized (lock) {
                long now = System.nanoTime();
                long scheduled;
                if (!initialized[0]) {
                    scheduled = now;
                    initialized[0] = true;
                } else {
                    scheduled = (nextAllowedNanos[0] - now > 0L) ? nextAllowedNanos[0] : now;
                }
                waitNanos = scheduled - now;
                nextAllowedNanos[0] = scheduled + intervalNanos;
            }
            if (waitNanos > 0L) {
                LockSupport.parkNanos(waitNanos);
            }
        };
    }
}
