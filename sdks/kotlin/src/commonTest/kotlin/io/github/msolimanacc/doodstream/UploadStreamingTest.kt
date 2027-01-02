package io.github.msolimanacc.doodstream

import io.github.msolimanacc.doodstream.domain.ApiException
import io.github.msolimanacc.doodstream.domain.DoodStreamConfig
import io.github.msolimanacc.doodstream.domain.HttpResponse
import io.github.msolimanacc.doodstream.domain.MultipartFilePart
import io.github.msolimanacc.doodstream.domain.RateLimitException
import io.github.msolimanacc.doodstream.domain.RetryPolicy
import io.github.msolimanacc.doodstream.infrastructure.MultipartBuilder
import kotlinx.coroutines.test.runTest
import kotlinx.io.Buffer
import kotlinx.io.files.Path
import kotlinx.io.files.SystemFileSystem
import kotlinx.io.files.SystemTemporaryDirectory
import kotlinx.io.readByteArray
import kotlinx.io.writeString
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertTrue
import kotlin.time.Duration.Companion.milliseconds

class UploadStreamingTest {

    @Test
    fun nonReplayableSourceIsNeverRetriedOn429() = runTest {
        var postAttempts = 0
        val client = DoodStreamClient(
            DoodStreamConfig(
                apiKey = TEST_API_KEY,
                retryPolicy = RetryPolicy(maxRetries = 3, baseDelay = 0.milliseconds, jitterFactor = 0.0),
                sleeper = { },
                transport = MockHttpTransport(
                    getHandler = { okResponse(readFixture("upload_server.json")) },
                    postHandler = { req ->
                        postAttempts++
                        assertFalse(req.isReplayable)
                        assertEquals("video-bytes", req.bodyBytes.decodeToString())
                        HttpResponse(statusCode = 429, body = readFixture("error_rate_limit_429_string_status.json"))
                    },
                ),
            ),
        )

        val source = Buffer().apply { writeString("video-bytes") }
        assertFailsWith<RateLimitException> {
            client.upload.uploadFile(source = source, fileName = "stream.mp4")
        }
        assertEquals(1, postAttempts)
    }

    @Test
    fun replayableFactoryRetriesOn429ReusingSameUploadServerUrlAndNeverRetriesOn5xx() = runTest {
        var serverCalls = 0
        var postAttempts = 0
        var factoryCalls = 0
        val client = DoodStreamClient(
            DoodStreamConfig(
                apiKey = TEST_API_KEY,
                retryPolicy = RetryPolicy(maxRetries = 2, baseDelay = 0.milliseconds, jitterFactor = 0.0),
                sleeper = { },
                transport = MockHttpTransport(
                    getHandler = {
                        serverCalls++
                        okResponse(readFixture("upload_server.json"))
                    },
                    postHandler = { req ->
                        postAttempts++
                        assertTrue(req.isReplayable)
                        assertEquals("https://xxx.cloudatacdn.com/upload/01?$TEST_API_KEY", req.absoluteUrl)
                        assertEquals("payload", req.bodyBytes.decodeToString())
                        if (postAttempts == 1) {
                            HttpResponse(statusCode = 429, body = readFixture("error_rate_limit_429_string_status.json"))
                        } else {
                            okResponse(readFixture("upload_local_file.json"))
                        }
                    },
                ),
            ),
        )

        val uploaded = client.upload.uploadFile(fileName = "retry.mp4") {
            factoryCalls++
            Buffer().apply { writeString("payload") }
        }
        assertEquals("xxx", uploaded.fileCode)
        assertEquals(1, serverCalls)
        assertEquals(2, postAttempts)
        assertEquals(2, factoryCalls)

        // 5xx MUST NOT retry even when replayable
        var post5xx = 0
        val c5xx = DoodStreamClient(
            DoodStreamConfig(
                apiKey = TEST_API_KEY,
                retryPolicy = RetryPolicy(maxRetries = 2, baseDelay = 0.milliseconds, jitterFactor = 0.0),
                sleeper = { },
                transport = MockHttpTransport(
                    getHandler = { okResponse(readFixture("upload_server.json")) },
                    postHandler = {
                        post5xx++
                        HttpResponse(statusCode = 502, body = readFixture("upload_cdn_html_error.txt"))
                    },
                ),
            ),
        )
        assertFailsWith<ApiException> {
            c5xx.upload.uploadFile(fileName = "no-retry-5xx.mp4") {
                Buffer().apply { writeString("payload") }
            }
        }
        assertEquals(1, post5xx)
    }

    @Test
    fun uploadFileFromPathStreamsViaSystemFileSystem() = runTest {
        val tempPath = Path(SystemTemporaryDirectory, "tmp-doodstream-upload-test.bin")
        SystemFileSystem.sink(tempPath).use { sink ->
            val buf = Buffer().apply { writeString("from-disk-content") }
            sink.write(buf, buf.size)
        }
        try {
            var postAttempts = 0
            val client = DoodStreamClient(
                DoodStreamConfig(
                    apiKey = TEST_API_KEY,
                    retryPolicy = RetryPolicy(maxRetries = 1, baseDelay = 0.milliseconds, jitterFactor = 0.0),
                    sleeper = { },
                    transport = MockHttpTransport(
                        getHandler = { okResponse(readFixture("upload_server.json")) },
                        postHandler = { req ->
                            postAttempts++
                            assertTrue(req.isReplayable)
                            assertEquals("from-disk-content", req.bodyBytes.decodeToString())
                            if (postAttempts == 1) {
                                HttpResponse(statusCode = 429, body = readFixture("error_rate_limit_429_string_status.json"))
                            } else {
                                okResponse(readFixture("upload_local_file.json"))
                            }
                        },
                    ),
                ),
            )
            val result = client.upload.uploadFileFromPath(tempPath.toString(), folderId = "55")
            assertEquals("xxx", result.fileCode)
            assertEquals(2, postAttempts)
        } finally {
            SystemFileSystem.delete(tempPath, mustExist = false)
        }
    }

    @Test
    fun uploadQueryApiKeyIsPercentEncoded() = runTest {
        val specialKey = "key+with&special#chars"
        val mock = MockHttpTransport(
            getHandler = { okResponse(readFixture("upload_server.json")) },
            postHandler = { okResponse(readFixture("upload_local_file.json")) },
        )
        val client = DoodStreamClient(DoodStreamConfig(apiKey = specialKey, retryPolicy = RetryPolicy.NONE, transport = mock))
        client.upload.uploadFile(Buffer().apply { writeString("data") }, "special.mp4")

        val post = mock.recordedPosts.single()
        assertEquals("https://xxx.cloudatacdn.com/upload/01?key%2Bwith%26special%23chars", post.absoluteUrl)
        assertEquals(specialKey, post.fields["api_key"])
    }

    @Test
    fun multipartBuilderEscapesBackslashBeforeQuoteAndStripsControlChars() {
        val part = MultipartFilePart.fromSource(
            source = Buffer().apply { writeString("abc") },
            fileName = "bad\\name\"\r\n\u0007.mp4",
            contentType = "video/mp4\r\nX-Evil: 1\u0000",
        )
        val built = MultipartBuilder.buildStreaming(
            fields = linkedMapOf("api_key" to "key\r\nInjected: yes", "fld_id" to "12\r\n3"),
            filePart = part,
            boundary = "TESTBOUNDARY",
        )
        val wire = built.openSource().use { it.readByteArray() }.decodeToString()
        // Escapes \ BEFORE " -> \\ and \" ; strips CR/LF and control char \u0007
        assertTrue(wire.contains("""filename="bad\\name\".mp4""""), "wire=$wire")
        assertTrue(wire.contains("Content-Type: video/mp4X-Evil: 1\r\n"), "wire=$wire")
        assertFalse(wire.contains("bad\\name\"\r\n"))
        assertTrue(wire.contains("keyInjected: yes"))
        assertTrue(wire.contains("123\r\n"))
        assertFalse(wire.contains("\u0007"))
        assertFalse(wire.contains("\u0000"))
    }
}
