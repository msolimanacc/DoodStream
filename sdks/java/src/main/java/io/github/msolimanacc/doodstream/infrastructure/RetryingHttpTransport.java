package io.github.msolimanacc.doodstream.infrastructure;

import io.github.msolimanacc.doodstream.domain.*;

import java.time.Duration;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.ThreadLocalRandom;
import java.util.function.DoubleSupplier;

/**
 * Decorates an {@link HttpTransport} with idempotency-safe retries:
 * <ul>
 *     <li>HTTP 429 and API-level 429 are retried on all GET requests and ONLY replayable POST uploads.</li>
 *     <li>Transient 5xx ({@code 500, 502, 503, 504}) are retried ONLY on idempotent read GET requests.</li>
 *     <li>Non-replayable uploads are never retried and never buffered into memory.</li>
 * </ul>
 */
public final class RetryingHttpTransport implements HttpTransport {

    private static final Set<Integer> TRANSIENT_5XX = Set.of(500, 502, 503, 504);

    private final HttpTransport inner;
    private final RetryPolicy policy;
    private final String apiKey;
    private final Sleeper sleeper;
    private final RateLimiter rateLimiter;
    private final DoubleSupplier randomSupplier;

    public RetryingHttpTransport(HttpTransport inner, RetryPolicy policy, String apiKey, Sleeper sleeper) {
        this(inner, policy, apiKey, sleeper, null, () -> ThreadLocalRandom.current().nextDouble());
    }

    public RetryingHttpTransport(
            HttpTransport inner,
            RetryPolicy policy,
            String apiKey,
            Sleeper sleeper,
            RateLimiter rateLimiter
    ) {
        this(inner, policy, apiKey, sleeper, rateLimiter, () -> ThreadLocalRandom.current().nextDouble());
    }

    public RetryingHttpTransport(
            HttpTransport inner,
            RetryPolicy policy,
            String apiKey,
            Sleeper sleeper,
            DoubleSupplier randomSupplier
    ) {
        this(inner, policy, apiKey, sleeper, null, randomSupplier);
    }

    public RetryingHttpTransport(
            HttpTransport inner,
            RetryPolicy policy,
            String apiKey,
            Sleeper sleeper,
            RateLimiter rateLimiter,
            DoubleSupplier randomSupplier
    ) {
        this.inner = inner;
        this.policy = policy;
        this.apiKey = apiKey;
        this.sleeper = sleeper;
        this.rateLimiter = rateLimiter;
        this.randomSupplier = randomSupplier;
    }

    @Override
    public HttpResponse get(String path, Map<String, String> query, boolean idempotent) {
        for (int attempt = 0; ; attempt++) {
            acquirePermit();
            HttpResponse response = inner.get(path, query, idempotent);
            boolean retry = DoodStreamJson.isApiLevelRateLimit(response)
                    || (idempotent && TRANSIENT_5XX.contains(response.statusCode()));
            if (!retry || attempt >= policy.maxRetries()) {
                return response;
            }
            sleepForRetry(attempt, response.retryAfter());
        }
    }

    @Override
    public HttpResponse postMultipart(String absoluteUrl, Map<String, String> fields, MultipartFilePart filePart) {
        if (!filePart.replayable()) {
            acquirePermit();
            return inner.postMultipart(absoluteUrl, fields, filePart);
        }
        for (int attempt = 0; ; attempt++) {
            acquirePermit();
            HttpResponse response = inner.postMultipart(absoluteUrl, fields, filePart);
            if (!DoodStreamJson.isApiLevelRateLimit(response) || attempt >= policy.maxRetries()) {
                return response;
            }
            sleepForRetry(attempt, response.retryAfter());
        }
    }

    @Override
    public void close() {
        inner.close();
    }

    private void acquirePermit() {
        if (rateLimiter != null) {
            rateLimiter.acquire();
        }
    }

    private void sleepForRetry(int attempt, Duration retryAfter) {
        Duration delay = computeDelay(attempt, retryAfter);
        try {
            sleeper.sleep(delay);
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
            throw new NetworkException("Retry wait was interrupted.", false, apiKey);
        }
    }

    private Duration computeDelay(int attempt, Duration retryAfter) {
        Duration maxDelay = policy.maxDelay();
        if (retryAfter != null) {
            if (retryAfter.isNegative()) {
                return Duration.ZERO;
            }
            if (maxDelay != null && !maxDelay.isNegative() && retryAfter.compareTo(maxDelay) > 0) {
                return maxDelay;
            }
            return retryAfter;
        }
        if (policy.baseDelay().isZero() || policy.baseDelay().isNegative()
                || maxDelay == null || maxDelay.isZero() || maxDelay.isNegative()) {
            return Duration.ZERO;
        }
        double baseMs = policy.baseDelay().toMillis();
        double maxMs = maxDelay.toMillis();
        double expMs = baseMs * Math.pow(2.0, attempt);
        if (maxMs > 0.0 && expMs > maxMs) {
            expMs = maxMs;
        }
        if (policy.jitterFactor() > 0.0) {
            double sample = Math.max(0.0, Math.min(1.0, randomSupplier.getAsDouble()));
            expMs = expMs * (1.0 + policy.jitterFactor() * sample);
            if (maxMs > 0.0 && expMs > maxMs) {
                expMs = maxMs;
            }
        }
        if (!Double.isFinite(expMs) || expMs <= 0.0) {
            return Duration.ZERO;
        }
        return Duration.ofMillis(Math.round(expMs));
    }
}
