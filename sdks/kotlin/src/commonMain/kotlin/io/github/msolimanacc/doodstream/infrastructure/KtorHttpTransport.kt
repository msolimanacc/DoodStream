package io.github.msolimanacc.doodstream.infrastructure

import io.github.msolimanacc.doodstream.domain.DoodStreamConfig
import io.github.msolimanacc.doodstream.domain.HttpResponse
import io.github.msolimanacc.doodstream.domain.HttpTransport
import io.github.msolimanacc.doodstream.domain.MultipartFilePart
import io.github.msolimanacc.doodstream.domain.NetworkException
import io.ktor.client.HttpClient
import io.ktor.client.network.sockets.ConnectTimeoutException
import io.ktor.client.network.sockets.SocketTimeoutException
import io.ktor.client.plugins.HttpRequestTimeoutException
import io.ktor.client.plugins.HttpTimeout
import io.ktor.client.plugins.timeout
import io.ktor.client.request.get
import io.ktor.client.request.post
import io.ktor.client.request.setBody
import io.ktor.client.statement.bodyAsText
import io.ktor.http.ContentType
import io.ktor.http.content.OutgoingContent
import io.ktor.utils.io.ByteWriteChannel
import io.ktor.utils.io.writeFully
import kotlinx.coroutines.CancellationException
import kotlin.time.Duration

/**
 * Default Ktor 3.6.3 [HttpTransport] with `followRedirects = false`, `expectSuccess = false`,
 * streaming multipart uploads over [kotlinx.io.Source], and strict error redaction (zero raw causes).
 */
class KtorHttpTransport(
    private val config: DoodStreamConfig,
    private val client: HttpClient = HttpClient(createDefaultHttpEngine()) {
        followRedirects = false
        expectSuccess = false
        install(HttpTimeout) {
            requestTimeoutMillis = config.requestTimeout.inWholeMilliseconds
            connectTimeoutMillis = config.requestTimeout.inWholeMilliseconds
            socketTimeoutMillis = config.requestTimeout.inWholeMilliseconds
        }
    },
    private val ownsClient: Boolean = true,
) : HttpTransport {

    override suspend fun get(
        path: String,
        query: Map<String, String?>,
        isIdempotent: Boolean,
    ): HttpResponse {
        val url = buildUrl(config.baseUrl, path, query)
        return try {
            val response = client.get(url) {
                timeout {
                    requestTimeoutMillis = config.requestTimeout.inWholeMilliseconds
                    connectTimeoutMillis = config.requestTimeout.inWholeMilliseconds
                    socketTimeoutMillis = config.requestTimeout.inWholeMilliseconds
                }
            }
            toHttpResponse(response)
        } catch (e: CancellationException) {
            throw e
        } catch (e: HttpRequestTimeoutException) {
            throw timeoutException("Request", config.requestTimeout, e)
        } catch (e: ConnectTimeoutException) {
            throw timeoutException("Request", config.requestTimeout, e)
        } catch (e: SocketTimeoutException) {
            throw timeoutException("Request", config.requestTimeout, e)
        } catch (e: Exception) {
            throw NetworkException(
                "HTTP GET failed: ${ApiKeyRedactor.redact(e.message, config.apiKey)}",
                isTimeout = false,
                apiKey = config.apiKey,
            )
        }
    }

    override suspend fun postMultipart(
        absoluteUrl: String,
        fields: Map<String, String>,
        filePart: MultipartFilePart,
    ): HttpResponse {
        val streaming = MultipartBuilder.buildStreaming(fields, filePart)
        return try {
            val response = client.post(absoluteUrl) {
                timeout {
                    requestTimeoutMillis = config.uploadTimeout.inWholeMilliseconds
                    connectTimeoutMillis = config.requestTimeout.inWholeMilliseconds
                    socketTimeoutMillis = config.uploadTimeout.inWholeMilliseconds
                }
                setBody(StreamingOutgoingContent(streaming))
            }
            toHttpResponse(response)
        } catch (e: CancellationException) {
            throw e
        } catch (e: HttpRequestTimeoutException) {
            throw timeoutException("Upload", config.uploadTimeout, e)
        } catch (e: ConnectTimeoutException) {
            throw timeoutException("Upload", config.requestTimeout, e)
        } catch (e: SocketTimeoutException) {
            throw timeoutException("Upload", config.uploadTimeout, e)
        } catch (e: Exception) {
            throw NetworkException(
                "Multipart upload failed: ${ApiKeyRedactor.redact(e.message, config.apiKey)}",
                isTimeout = false,
                apiKey = config.apiKey,
            )
        }
    }

    private fun timeoutException(label: String, timeout: Duration, cause: Exception): NetworkException =
        NetworkException(
            "$label timed out after $timeout: ${ApiKeyRedactor.redact(cause.message, config.apiKey)}",
            isTimeout = true,
            apiKey = config.apiKey,
        )

    private suspend fun toHttpResponse(response: io.ktor.client.statement.HttpResponse): HttpResponse {
        val body = response.bodyAsText()
        val headerMap = linkedMapOf<String, String>()
        var retryAfterHeader: String? = null
        response.headers.forEach { key, values ->
            val joined = values.joinToString(", ")
            headerMap[key] = joined
            if (key.equals("Retry-After", ignoreCase = true)) {
                retryAfterHeader = values.firstOrNull()
            }
        }
        val retryAfter: Duration? = ApiKeyRedactor.parseRetryAfter(
            headerValue = retryAfterHeader,
            nowEpochMillis = currentEpochMillis(),
            maxRetryAfter = config.retryPolicy.maxRetryAfter,
        )
        return HttpResponse(
            statusCode = response.status.value,
            body = body,
            headers = headerMap,
            retryAfter = retryAfter,
        )
    }

    private fun buildUrl(baseUrl: String, path: String, query: Map<String, String?>): String {
        val normalizedPath = if (path.startsWith("/")) path else "/$path"
        val sb = StringBuilder(baseUrl).append(normalizedPath)
        var first = true
        for ((key, value) in query) {
            if (value == null) continue
            sb.append(if (first) '?' else '&')
            first = false
            sb.append(io.github.msolimanacc.doodstream.domain.DoodStreamException.percentEncodeComponent(key))
            sb.append('=')
            sb.append(io.github.msolimanacc.doodstream.domain.DoodStreamException.percentEncodeComponent(value))
        }
        return sb.toString()
    }

    override fun close() {
        if (ownsClient) {
            client.close()
        }
    }

    override fun toString(): String =
        "KtorHttpTransport(baseUrl=${config.baseUrl}, followRedirects=false)"
}

private class StreamingOutgoingContent(
    private val streaming: StreamingMultipartBody,
) : OutgoingContent.WriteChannelContent() {
    override val contentType: ContentType = ContentType.parse(streaming.contentTypeHeader)
    override val contentLength: Long? = streaming.contentLength

    override suspend fun writeTo(channel: ByteWriteChannel) {
        val chunk = ByteArray(8192)
        streaming.openSource().use { source ->
            while (true) {
                val read = source.readAtMostTo(chunk, 0, chunk.size)
                if (read == -1) break
                if (read > 0) {
                    channel.writeFully(chunk, 0, read)
                }
            }
        }
    }
}
