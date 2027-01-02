package io.github.msolimanacc.doodstream

import io.github.msolimanacc.doodstream.domain.ApiException
import io.github.msolimanacc.doodstream.domain.DoodStreamConfig
import io.github.msolimanacc.doodstream.domain.DoodStreamException
import io.github.msolimanacc.doodstream.domain.HttpResponse
import io.github.msolimanacc.doodstream.domain.RateLimitException
import io.github.msolimanacc.doodstream.domain.RateLimiter
import io.github.msolimanacc.doodstream.domain.RetryPolicy
import io.github.msolimanacc.doodstream.infrastructure.ApiKeyRedactor
import io.github.msolimanacc.doodstream.infrastructure.RetryingHttpTransport
import kotlinx.coroutines.test.runTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue
import kotlin.time.Duration
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.seconds

class RetryAndRedactionTest {

    @Test
    fun retryMatrix13ReadGetsRetryOn5xxAndAll20GetsRetryOn429() = runTest {
        val readCalls: List<suspend (DoodStreamClient) -> Unit> = listOf(
            { it.account.getInfo() },
            { it.account.getStats() },
            { it.account.getDmcaList() },
            { it.upload.getUploadServer() },
            { it.remoteUpload.list() },
            { it.remoteUpload.getStatus("abc") },
            { it.remoteUpload.getSlots() },
            { it.folders.list() },
            { it.files.list() },
            { it.files.checkStatus("abc") },
            { it.files.getInfo("abc") },
            { it.files.getImages("abc") },
            { it.files.searchVideos("abc") },
        )

        val mutatingCalls: List<suspend (DoodStreamClient) -> Unit> = listOf(
            { it.upload.cloneFile("abc") },
            { it.remoteUpload.add("https://example.com/a.mp4") },
            { it.remoteUpload.restartErrors() },
            { it.folders.create("f") },
            { it.folders.rename("1", "g") },
            { it.files.rename("abc", "t") },
            { it.files.move("abc", "1") },
        )

        assertEquals(13, readCalls.size)
        assertEquals(7, mutatingCalls.size)

        // All 13 reads retry on HTTP 503
        for ((idx, call) in readCalls.withIndex()) {
            var attempts = 0
            val client = DoodStreamClient(
                DoodStreamConfig(
                    apiKey = TEST_API_KEY,
                    retryPolicy = RetryPolicy(maxRetries = 1, baseDelay = 0.milliseconds, jitterFactor = 0.0),
                    sleeper = { },
                    transport = MockHttpTransport(getHandler = {
                        attempts++
                        HttpResponse(statusCode = 503, body = "Service Unavailable")
                    }),
                ),
            )
            assertFailsWith<ApiException>("read #$idx should fail after retry") { call(client) }
            assertEquals(2, attempts, "read #$idx must retry on 5xx")
        }

        // All 7 mutations NEVER retry on HTTP 503
        for ((idx, call) in mutatingCalls.withIndex()) {
            var attempts = 0
            val client = DoodStreamClient(
                DoodStreamConfig(
                    apiKey = TEST_API_KEY,
                    retryPolicy = RetryPolicy(maxRetries = 2, baseDelay = 0.milliseconds, jitterFactor = 0.0),
                    sleeper = { },
                    transport = MockHttpTransport(getHandler = {
                        attempts++
                        HttpResponse(statusCode = 503, body = "Service Unavailable")
                    }),
                ),
            )
            assertFailsWith<ApiException>("mutating #$idx should fail without retry") { call(client) }
            assertEquals(1, attempts, "mutating #$idx must NOT retry on 5xx")
        }

        // ALL 20 GETs retry on 429
        for ((idx, call) in (readCalls + mutatingCalls).withIndex()) {
            var attempts = 0
            val client = DoodStreamClient(
                DoodStreamConfig(
                    apiKey = TEST_API_KEY,
                    retryPolicy = RetryPolicy(maxRetries = 1, baseDelay = 0.milliseconds, jitterFactor = 0.0),
                    sleeper = { },
                    transport = MockHttpTransport(getHandler = {
                        attempts++
                        HttpResponse(statusCode = 429, body = readFixture("error_rate_limit_429_string_status.json"))
                    }),
                ),
            )
            assertFailsWith<RateLimitException>("op #$idx should throw RateLimitException") { call(client) }
            assertEquals(2, attempts, "op #$idx must retry on 429")
        }
    }

    @Test
    fun rateLimiterRunsOncePerAttemptInsideRetryingHttpTransportForCustomTransport() = runTest {
        var acquireCount = 0
        var attempts = 0
        val sleeps = mutableListOf<Duration>()
        val client = DoodStreamClient(
            DoodStreamConfig(
                apiKey = TEST_API_KEY,
                retryPolicy = RetryPolicy(maxRetries = 2, baseDelay = 100.milliseconds, jitterFactor = 0.0),
                rateLimiter = RateLimiter { acquireCount++ },
                sleeper = { sleeps += it },
                transport = MockHttpTransport(getHandler = {
                    attempts++
                    if (attempts < 3) {
                        HttpResponse(statusCode = 429, body = readFixture("error_rate_limit_429_string_status.json"))
                    } else {
                        okResponse(readFixture("account_info.json"))
                    }
                }),
            ),
        )

        client.account.getInfo()
        assertEquals(3, attempts)
        assertEquals(3, acquireCount)
        assertEquals(listOf(100.milliseconds, 200.milliseconds), sleeps)
    }

    @Test
    fun retryAfterGuardsAndMaxRetryAfterCap() = runTest {
        val cap = 5.seconds
        assertNull(ApiKeyRedactor.parseRetryAfter("NaN", nowEpochMillis = 0L, maxRetryAfter = cap))
        assertNull(ApiKeyRedactor.parseRetryAfter("Infinity", nowEpochMillis = 0L, maxRetryAfter = cap))
        assertNull(ApiKeyRedactor.parseRetryAfter("-Infinity", nowEpochMillis = 0L, maxRetryAfter = cap))
        assertNull(ApiKeyRedactor.parseRetryAfter("Inf", nowEpochMillis = 0L, maxRetryAfter = cap))
        assertNull(ApiKeyRedactor.parseRetryAfter("-Inf", nowEpochMillis = 0L, maxRetryAfter = cap))
        // Non-ASCII digits must be rejected
        assertNull(ApiKeyRedactor.parseRetryAfter("\u0663", nowEpochMillis = 0L, maxRetryAfter = cap))
        assertNull(ApiKeyRedactor.parseRetryAfter("\uFF15", nowEpochMillis = 0L, maxRetryAfter = cap))
        // Negative returns 0
        assertEquals(Duration.ZERO, ApiKeyRedactor.parseRetryAfter("-5", nowEpochMillis = 0L, maxRetryAfter = cap))
        // Overflow / huge number capped at maxRetryAfter
        assertEquals(cap, ApiKeyRedactor.parseRetryAfter("999999999999999999999999", nowEpochMillis = 0L, maxRetryAfter = cap))
        assertEquals(cap, ApiKeyRedactor.parseRetryAfter("1e308", nowEpochMillis = 0L, maxRetryAfter = cap))
        assertEquals(2.seconds, ApiKeyRedactor.parseRetryAfter("2", nowEpochMillis = 0L, maxRetryAfter = cap))

        // HTTP-date (RFC 1123): Sun, 06 Nov 1994 08:49:37 GMT = 784111777000L
        assertEquals(
            3.seconds,
            ApiKeyRedactor.parseRetryAfter(
                "Sun, 06 Nov 1994 08:49:37 GMT",
                nowEpochMillis = 784111774000L,
                maxRetryAfter = cap,
            ),
        )
        assertEquals(
            Duration.ZERO,
            ApiKeyRedactor.parseRetryAfter(
                "Sun, 06 Nov 1994 08:49:37 GMT",
                nowEpochMillis = 784111780000L,
                maxRetryAfter = cap,
            ),
        )

        // Cap propagated cleanly to RateLimitException and sleep
        val sleeps = mutableListOf<Duration>()
        val client = DoodStreamClient(
            DoodStreamConfig(
                apiKey = TEST_API_KEY,
                retryPolicy = RetryPolicy(maxRetries = 1, maxRetryAfter = 2.seconds),
                sleeper = { sleeps += it },
                transport = MockHttpTransport(getHandler = {
                    HttpResponse(
                        statusCode = 429,
                        body = readFixture("error_rate_limit_429_string_status.json"),
                        retryAfter = 60.seconds,
                    )
                }),
            ),
        )
        val ex = assertFailsWith<RateLimitException> { client.account.getInfo() }
        assertEquals(2.seconds, ex.retryAfter)
        assertEquals(listOf(2.seconds), sleeps)
    }

    @Test
    fun strictApiKeyRedactionAcrossPatternsSnippetsAndToString() {
        val secret = "my_secret_api_key_999"

        // JSON preserves closing quote
        val json = """{"api_key":"$secret","key": "$secret","ok":true}"""
        assertEquals("""{"api_key":"[REDACTED]","key": "[REDACTED]","ok":true}""", ApiKeyRedactor.redact(json, null))

        // Bare ?{api_key} preserves & and does NOT mangle ?page=1 or ?key=[REDACTED]
        assertEquals(
            "https://cdn.example/upload/01?[REDACTED]",
            ApiKeyRedactor.redact("https://cdn.example/upload/01?rawSecretToken", null),
        )
        assertEquals(
            "https://cdn.example/upload/01?[REDACTED]&foo=bar",
            ApiKeyRedactor.redact("https://cdn.example/upload/01?rawSecretToken&foo=bar", null),
        )
        assertEquals(
            "https://doodapi.co/api/file/list?page=1&key=[REDACTED]",
            ApiKeyRedactor.redact("https://doodapi.co/api/file/list?page=1&key=$secret", null),
        )
        assertEquals(
            "https://doodapi.co/api/file/list?key=[REDACTED]",
            ApiKeyRedactor.redact("https://doodapi.co/api/file/list?key=[REDACTED]", null),
        )

        // Redact BEFORE truncation (key straddling truncation boundary)
        val prefix = "a".repeat(25)
        val body = "$prefix$secret"
        val snippet = ApiKeyRedactor.createSnippet(body, secret, maxLen = 30)
        assertFalse(snippet.contains(secret))
        assertFalse(snippet.contains("my_se"))
        assertTrue(snippet.contains("[RED"))

        // Exception never keeps raw cause
        val ex = DoodStreamException("boom $secret", secret)
        assertNull(ex.cause)
        assertFalse(ex.message!!.contains(secret))
        assertTrue(ex.message!!.contains("[REDACTED]"))

        // toString() redacted on config, client, all services, and retrying transport
        val mock = MockHttpTransport()
        val config = DoodStreamConfig(apiKey = secret, transport = mock)
        val client = DoodStreamClient(config)
        val retrying = RetryingHttpTransport(mock, RetryPolicy.NONE, secret, { }, { 0.0 })
        val strings = listOf(
            config.toString(),
            client.toString(),
            client.account.toString(),
            client.upload.toString(),
            client.remoteUpload.toString(),
            client.folders.toString(),
            client.files.toString(),
            client.extras.toString(),
            retrying.toString(),
        )
        for (s in strings) {
            assertFalse(s.contains(secret), "toString leaked API key: $s")
        }
    }
}
