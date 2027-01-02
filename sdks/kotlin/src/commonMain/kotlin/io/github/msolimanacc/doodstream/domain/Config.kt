package io.github.msolimanacc.doodstream.domain

import io.github.msolimanacc.doodstream.application.Validation
import kotlinx.coroutines.delay
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlin.random.Random
import kotlin.time.Duration
import kotlin.time.Duration.Companion.hours
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.minutes
import kotlin.time.Duration.Companion.nanoseconds
import kotlin.time.Duration.Companion.seconds
import kotlin.time.TimeSource

/**
 * Optional client-side rate limiter invoked once per HTTP attempt inside the retry transport.
 */
fun interface RateLimiter {
    suspend fun acquire()

    companion object {
        /**
         * Creates a coroutine-safe fixed-interval rate limiter using a monotonic clock.
         */
        fun fixedRate(requestsPerSecond: Double = 10.0): RateLimiter {
            if (!requestsPerSecond.isFinite() || requestsPerSecond <= 0.0) {
                throw ValidationException("requestsPerSecond", "requestsPerSecond must be a positive finite number.")
            }
            val interval = (1_000_000_000.0 / requestsPerSecond).toLong().coerceAtLeast(1L).nanoseconds
            val mutex = Mutex()
            val timeSource = TimeSource.Monotonic
            var nextAllowedMark: TimeSource.Monotonic.ValueTimeMark? = null
            return RateLimiter {
                val waitDuration = mutex.withLock {
                    val now = timeSource.markNow()
                    val scheduled = nextAllowedMark
                    if (scheduled == null || scheduled <= now) {
                        nextAllowedMark = now + interval
                        Duration.ZERO
                    } else {
                        val remaining = scheduled - now
                        nextAllowedMark = scheduled + interval
                        remaining
                    }
                }
                if (waitDuration > Duration.ZERO) {
                    delay(waitDuration)
                }
            }
        }
    }
}

/**
 * Delay abstraction invoked between retry attempts (injectable for deterministic tests).
 */
fun interface Sleeper {
    suspend fun sleep(duration: Duration)
}

/**
 * Retry and backoff settings for idempotency-safe retries.
 */
data class RetryPolicy(
    val maxRetries: Int = 3,
    val baseDelay: Duration = 500.milliseconds,
    val maxDelay: Duration = 30.seconds,
    val jitterFactor: Double = 0.25,
    val maxRetryAfter: Duration = 1.hours,
) {
    init {
        if (maxRetries < 0) {
            throw ValidationException("maxRetries", "maxRetries cannot be negative.")
        }
        if (baseDelay.isNegative()) {
            throw ValidationException("baseDelay", "baseDelay cannot be negative.")
        }
        if (maxDelay.isNegative()) {
            throw ValidationException("maxDelay", "maxDelay cannot be negative.")
        }
        if (!jitterFactor.isFinite() || jitterFactor < 0.0 || jitterFactor > 1.0) {
            throw ValidationException("jitterFactor", "jitterFactor must be between 0.0 and 1.0.")
        }
        if (maxRetryAfter.isNegative()) {
            throw ValidationException("maxRetryAfter", "maxRetryAfter cannot be negative.")
        }
    }

    companion object {
        val NONE = RetryPolicy(maxRetries = 0)
    }
}

/**
 * Immutable configuration for [io.github.msolimanacc.doodstream.DoodStreamClient].
 * Always redacts [apiKey] in [toString].
 */
class DoodStreamConfig(
    apiKey: String,
    baseUrl: String = DEFAULT_BASE_URL,
    embedBaseUrl: String = DEFAULT_EMBED_BASE_URL,
    val requestTimeout: Duration = DEFAULT_REQUEST_TIMEOUT,
    val uploadTimeout: Duration = DEFAULT_UPLOAD_TIMEOUT,
    val retryPolicy: RetryPolicy = RetryPolicy(),
    val transport: HttpTransport? = null,
    val rateLimiter: RateLimiter? = null,
    val sleeper: Sleeper = Sleeper { delay(it) },
    val randomProvider: () -> Double = { Random.nextDouble() },
) {
    val apiKey: String = Validation.requireNonEmpty(apiKey, "apiKey")
    val baseUrl: String = Validation.normalizeHttpBaseUrl(baseUrl, "baseUrl")
    val embedBaseUrl: String = Validation.normalizeHttpBaseUrl(embedBaseUrl, "embedBaseUrl")

    init {
        if (requestTimeout <= Duration.ZERO) {
            throw ValidationException("requestTimeout", "requestTimeout must be positive.")
        }
        if (uploadTimeout <= Duration.ZERO) {
            throw ValidationException("uploadTimeout", "uploadTimeout must be positive.")
        }
    }

    override fun toString(): String =
        "DoodStreamConfig(apiKey=${DoodStreamException.REDACTED_MARKER}, baseUrl=$baseUrl, " +
            "embedBaseUrl=$embedBaseUrl, requestTimeout=$requestTimeout, uploadTimeout=$uploadTimeout, " +
            "retryPolicy=$retryPolicy, rateLimiterEnabled=${rateLimiter != null})"

    companion object {
        const val DEFAULT_BASE_URL = "https://doodapi.co/api"
        const val DEFAULT_EMBED_BASE_URL = "https://dood.so"
        val DEFAULT_REQUEST_TIMEOUT: Duration = 30.seconds
        val DEFAULT_UPLOAD_TIMEOUT: Duration = 10.minutes
    }
}
