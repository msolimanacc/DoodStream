package io.github.msolimanacc.doodstream.infrastructure

import io.github.msolimanacc.doodstream.domain.MultipartFilePart
import kotlinx.io.Buffer
import kotlinx.io.RawSource
import kotlinx.io.Source
import kotlinx.io.buffered
import kotlin.random.Random

/**
 * Streaming RFC 7578 `multipart/form-data` body built directly over [kotlinx.io.Source]
 * without buffering file content into RAM.
 */
class StreamingMultipartBody internal constructor(
    val boundary: String,
    val contentTypeHeader: String,
    val contentLength: Long?,
    private val prefixBytes: ByteArray,
    private val suffixBytes: ByteArray,
    private val filePart: MultipartFilePart,
) {
    fun openSource(): Source {
        val fileSource = filePart.openSource()
        val sources = listOf(
            Buffer().apply { write(prefixBytes) },
            fileSource,
            Buffer().apply { write(suffixBytes) },
        )
        return ChainedRawSource(sources).buffered()
    }
}

object MultipartBuilder {
    private const val CRLF = "\r\n"

    fun generateBoundary(): String {
        val chars = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz"
        return buildString(38) {
            append("----DoodStream")
            repeat(24) {
                append(chars[Random.nextInt(chars.length)])
            }
        }
    }

    fun buildStreaming(
        fields: Map<String, String>,
        filePart: MultipartFilePart,
        boundary: String = generateBoundary(),
    ): StreamingMultipartBody {
        val safeBoundary = ApiKeyRedactor.sanitizeHeaderValue(boundary, "----DoodStreamBoundary")
        val prefix = buildString {
            for ((rawName, rawValue) in fields) {
                val safeName = ApiKeyRedactor.escapeMultipartFilename(rawName)
                val safeValue = ApiKeyRedactor.stripCrLf(rawValue)
                append("--").append(safeBoundary).append(CRLF)
                append("Content-Disposition: form-data; name=\"").append(safeName).append("\"").append(CRLF)
                append(CRLF)
                append(safeValue).append(CRLF)
            }
            val safeFieldName = ApiKeyRedactor.escapeMultipartFilename(filePart.fieldName)
            val safeFileName = ApiKeyRedactor.escapeMultipartFilename(filePart.fileName)
            val safeContentType = ApiKeyRedactor.sanitizeHeaderValue(
                filePart.contentType,
                "application/octet-stream",
            )
            append("--").append(safeBoundary).append(CRLF)
            append("Content-Disposition: form-data; name=\"")
                .append(safeFieldName)
                .append("\"; filename=\"")
                .append(safeFileName)
                .append("\"")
                .append(CRLF)
            append("Content-Type: ").append(safeContentType).append(CRLF)
            append(CRLF)
        }.encodeToByteArray()

        val suffix = "$CRLF--$safeBoundary--$CRLF".encodeToByteArray()
        val totalLength = filePart.contentLength?.let { prefix.size.toLong() + it + suffix.size.toLong() }

        return StreamingMultipartBody(
            boundary = safeBoundary,
            contentTypeHeader = "multipart/form-data; boundary=$safeBoundary",
            contentLength = totalLength,
            prefixBytes = prefix,
            suffixBytes = suffix,
            filePart = filePart,
        )
    }
}

private class ChainedRawSource(
    private val sources: List<RawSource>,
) : RawSource {
    private var index = 0

    override fun readAtMostTo(sink: Buffer, byteCount: Long): Long {
        while (index < sources.size) {
            val read = sources[index].readAtMostTo(sink, byteCount)
            if (read != -1L) {
                return read
            }
            sources[index].close()
            index++
        }
        return -1L
    }

    override fun close() {
        var firstError: Throwable? = null
        while (index < sources.size) {
            try {
                sources[index].close()
            } catch (t: Throwable) {
                if (firstError == null) firstError = t
            }
            index++
        }
        if (firstError != null) throw firstError
    }
}
