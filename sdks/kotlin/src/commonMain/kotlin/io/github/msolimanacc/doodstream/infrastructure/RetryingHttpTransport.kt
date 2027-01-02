package io.github.msolimanacc.doodstream.infrastructure

import io.github.msolimanacc.doodstream.domain.DoodStreamException
import io.github.msolimanacc.doodstream.domain.HttpResponse
import io.github.msolimanacc.doodstream.domain.HttpTransport
import io.github.msolimanacc.doodstream.domain.MultipartFilePart
import io.github.msolimanacc.doodstream.domain.RateLimiter
import io.github.msolimanacc.doodstream.domain.RetryPolicy
import io.github.msolimanacc.doodstream.domain.Sleeper
import kotlin.math.pow
import kotlin.math.roundToLong
import kotlin.time.Duration
import kotlin.time.Duration.Companion.milliseconds

/**
 * Idempotency-safe retry decorator wrapping any [HttpTransport] (including custom transports):
 * - HTTP `429` or API-level envelope `429` retried on ALL 20 GETs and ONLY replayable `POST` uploads.
 * - Transient `5xx` retried ONLY on the 13 idempotent read GETs, never on the 7 mutating GETs or `POST` uploads.
 * - Optional [RateLimiter] is invoked once per attempt inside this decorator.
 */
class RetryingHttpTransport(
    private val inner: HttpTransport,
    private val policy: RetryPolicy,
    private val apiKey: String,
    private val sleeper: Sleeper,
    private val randomProvider: () -> Double = { 0.0 },
    private val rateLimiter: RateLimiter? = null,
) : HttpTransport {

    override suspend fun get(
        path: String,
        query: Map<String, String?>,
        isIdempotent: Boolean,
    ): HttpResponse {
        var attempt = 0
        while (true) {
            rateLimiter?.acquire()
            val rawResponse = inner.get(path, query, isIdempotent)
            val response = rawResponse.withCappedRetryAfter()
            val shouldRetry = shouldRetryGet(response, isIdempotent)
            if (!shouldRetry || attempt >= policy.maxRetries) {
                return response
            }
            sleeper.sleep(computeDelay(attempt, response.retryAfter))
            attempt++
        }
    }

    override suspend fun postMultipart(
        absoluteUrl: String,
        fields: Map<String, String>,
        filePart: MultipartFilePart,
    ): HttpResponse {
        if (!filePart.isReplayable) {
            rateLimiter?.acquire()
            return inner.postMultipart(absoluteUrl, fields, filePart).withCappedRetryAfter()
        }
        var attempt = 0
        while (true) {
            rateLimiter?.acquire()
            val rawResponse = inner.postMultipart(absoluteUrl, fields, filePart)
            val response = rawResponse.withCappedRetryAfter()
            if (!DoodStreamJson.isRateLimited(response) || attempt >= policy.maxRetries) {
                return response
            }
            sleeper.sleep(computeDelay(attempt, response.retryAfter))
            attempt++
        }
    }

    private fun HttpResponse.withCappedRetryAfter(): HttpResponse {
        val capped = DoodStreamJson.capRetryAfter(retryAfter, policy.maxRetryAfter)
        return if (capped == retryAfter) this else copy(retryAfter = capped)
    }

    private fun shouldRetryGet(response: HttpResponse, isIdempotent: Boolean): Boolean {
        if (DoodStreamJson.isRateLimited(response)) return true
        if (!isIdempotent) return false
        if (response.statusCode in 500..599) return true
        val envStatus = DoodStreamJson.tryReadEnvelopeStatus(response.body)
        return envStatus != null && envStatus in 500..599
    }

    private fun computeDelay(attempt: Int, retryAfter: Duration?): Duration {
        if (retryAfter != null) {
            return DoodStreamJson.capRetryAfter(retryAfter, policy.maxRetryAfter) ?: Duration.ZERO
        }
        val baseMs = policy.baseDelay.inWholeMilliseconds.toDouble()
        val maxMs = policy.maxDelay.inWholeMilliseconds.toDouble()
        if (baseMs <= 0.0 || maxMs <= 0.0) return Duration.ZERO

        var expMs = baseMs * 2.0.pow(attempt.toDouble())
        if (!expMs.isFinite() || expMs > maxMs) expMs = maxMs
        if (policy.jitterFactor > 0.0) {
            val sample = randomProvider().coerceIn(0.0, 1.0)
            expMs *= (1.0 + policy.jitterFactor * sample)
            if (!expMs.isFinite() || expMs > maxMs) expMs = maxMs
        }
        val rounded = expMs.roundToLong()
        return if (rounded <= 0L) Duration.ZERO else rounded.milliseconds
    }

    override fun close() {
        inner.close()
    }

    override fun toString(): String =
        "RetryingHttpTransport(apiKey=${DoodStreamException.REDACTED_MARKER}, " +
            "maxRetries=${policy.maxRetries}, maxRetryAfter=${policy.maxRetryAfter}, " +
            "rateLimiterEnabled=${rateLimiter != null})"
}
