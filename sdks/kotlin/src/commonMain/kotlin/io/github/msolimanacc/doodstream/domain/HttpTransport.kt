package io.github.msolimanacc.doodstream.domain

import kotlinx.io.Source
import kotlinx.io.buffered
import kotlinx.io.files.Path
import kotlinx.io.files.SystemFileSystem
import kotlin.time.Duration

/**
 * Normalized HTTP response returned by [HttpTransport] implementations.
 */
data class HttpResponse(
    val statusCode: Int,
    val body: String,
    val headers: Map<String, String> = emptyMap(),
    val retryAfter: Duration? = null,
)

/**
 * Streaming multipart file source backed by [kotlinx.io.Source] (zero `java.io.File` leakage).
 */
class MultipartFilePart private constructor(
    val fieldName: String,
    val fileName: String,
    val contentType: String,
    val isReplayable: Boolean,
    val contentLength: Long?,
    private val singleSource: Source?,
    private val sourceFactory: (() -> Source)?,
) {
    private var consumed = false

    /**
     * Opens a [Source] for streaming. For non-replayable sources, this may only be called once.
     */
    fun openSource(): Source {
        if (isReplayable) {
            return sourceFactory!!.invoke()
        }
        if (consumed) {
            throw IllegalStateException("Non-replayable upload source has already been consumed.")
        }
        consumed = true
        return singleSource!!
    }

    override fun toString(): String =
        "MultipartFilePart(fieldName=$fieldName, fileName=$fileName, contentType=$contentType, " +
            "isReplayable=$isReplayable, contentLength=$contentLength)"

    companion object {
        /**
         * Wraps a single-use non-replayable [Source]. Never buffered into memory and never retried on `429`.
         */
        fun fromSource(
            source: Source,
            fileName: String,
            contentType: String = "application/octet-stream",
            contentLength: Long? = null,
            fieldName: String = "file",
        ): MultipartFilePart {
            if (fileName.isBlank()) {
                throw ValidationException("fileName", "fileName is required and cannot be blank.")
            }
            if (contentLength != null && contentLength < 0L) {
                throw ValidationException("contentLength", "contentLength cannot be negative.")
            }
            return MultipartFilePart(
                fieldName = fieldName,
                fileName = fileName,
                contentType = contentType,
                isReplayable = false,
                contentLength = contentLength,
                singleSource = source,
                sourceFactory = null,
            )
        }

        /**
         * Wraps a replayable [Source] factory that may be safely re-invoked on `429` retries.
         */
        fun replayable(
            fileName: String,
            contentType: String = "application/octet-stream",
            contentLength: Long? = null,
            fieldName: String = "file",
            sourceFactory: () -> Source,
        ): MultipartFilePart {
            if (fileName.isBlank()) {
                throw ValidationException("fileName", "fileName is required and cannot be blank.")
            }
            if (contentLength != null && contentLength < 0L) {
                throw ValidationException("contentLength", "contentLength cannot be negative.")
            }
            return MultipartFilePart(
                fieldName = fieldName,
                fileName = fileName,
                contentType = contentType,
                isReplayable = true,
                contentLength = contentLength,
                singleSource = null,
                sourceFactory = sourceFactory,
            )
        }

        /**
         * Opens a replayable streaming upload source from a filesystem path using [SystemFileSystem].
         */
        fun fromPath(
            path: String,
            fileName: String? = null,
            contentType: String = "application/octet-stream",
            fieldName: String = "file",
        ): MultipartFilePart {
            if (path.isBlank()) {
                throw ValidationException("path", "path is required and cannot be blank.")
            }
            val fsPath = Path(path)
            val meta = SystemFileSystem.metadataOrNull(fsPath)
                ?: throw ValidationException("path", "File does not exist at path: $path")
            if (!meta.isRegularFile) {
                throw ValidationException("path", "Path is not a regular file: $path")
            }
            val resolvedName = if (!fileName.isNullOrBlank()) fileName else fsPath.name
            val size = meta.size.takeIf { it >= 0L }
            return replayable(
                fileName = resolvedName,
                contentType = contentType,
                contentLength = size,
                fieldName = fieldName,
                sourceFactory = { SystemFileSystem.source(fsPath).buffered() },
            )
        }
    }
}

/**
 * Low-level HTTP transport port used by all DoodStream services.
 */
interface HttpTransport : AutoCloseable {
    suspend fun get(
        path: String,
        query: Map<String, String?>,
        isIdempotent: Boolean,
    ): HttpResponse

    suspend fun postMultipart(
        absoluteUrl: String,
        fields: Map<String, String>,
        filePart: MultipartFilePart,
    ): HttpResponse

    override fun close() {}
}
