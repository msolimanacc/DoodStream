package io.github.msolimanacc.doodstream

import io.github.msolimanacc.doodstream.domain.HttpResponse
import io.github.msolimanacc.doodstream.domain.HttpTransport
import io.github.msolimanacc.doodstream.domain.MultipartFilePart
import kotlinx.io.readByteArray

expect fun readFixture(name: String): String

data class RecordedGet(
    val path: String,
    val query: Map<String, String?>,
    val isIdempotent: Boolean,
)

data class RecordedPost(
    val absoluteUrl: String,
    val fields: Map<String, String>,
    val fileName: String,
    val fieldName: String,
    val contentType: String,
    val isReplayable: Boolean,
    val bodyBytes: ByteArray,
)

class MockHttpTransport(
    private val getHandler: suspend (RecordedGet) -> HttpResponse = {
        error("Unexpected GET ${it.path}")
    },
    private val postHandler: suspend (RecordedPost) -> HttpResponse = {
        error("Unexpected POST ${it.absoluteUrl}")
    },
) : HttpTransport {
    val recordedGets = mutableListOf<RecordedGet>()
    val recordedPosts = mutableListOf<RecordedPost>()
    var closed = false

    override suspend fun get(
        path: String,
        query: Map<String, String?>,
        isIdempotent: Boolean,
    ): HttpResponse {
        val req = RecordedGet(path, query, isIdempotent)
        recordedGets += req
        return getHandler(req)
    }

    override suspend fun postMultipart(
        absoluteUrl: String,
        fields: Map<String, String>,
        filePart: MultipartFilePart,
    ): HttpResponse {
        val bytes = filePart.openSource().use { it.readByteArray() }
        val req = RecordedPost(
            absoluteUrl = absoluteUrl,
            fields = fields,
            fileName = filePart.fileName,
            fieldName = filePart.fieldName,
            contentType = filePart.contentType,
            isReplayable = filePart.isReplayable,
            bodyBytes = bytes,
        )
        recordedPosts += req
        return postHandler(req)
    }

    override fun close() {
        closed = true
    }

    override fun toString(): String = "MockHttpTransport(gets=${recordedGets.size}, posts=${recordedPosts.size})"
}

fun okResponse(body: String, statusCode: Int = 200, headers: Map<String, String> = emptyMap()) =
    HttpResponse(statusCode = statusCode, body = body, headers = headers)

const val TEST_API_KEY = "sk_test_super_secret_12345"
