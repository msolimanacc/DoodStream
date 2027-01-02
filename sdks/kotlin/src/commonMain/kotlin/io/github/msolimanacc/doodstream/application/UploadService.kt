package io.github.msolimanacc.doodstream.application

import io.github.msolimanacc.doodstream.domain.ClonedFile
import io.github.msolimanacc.doodstream.domain.DoodStreamException
import io.github.msolimanacc.doodstream.domain.HttpTransport
import io.github.msolimanacc.doodstream.domain.MultipartFilePart
import io.github.msolimanacc.doodstream.domain.UploadServer
import io.github.msolimanacc.doodstream.domain.UploadedFile
import io.github.msolimanacc.doodstream.infrastructure.DoodStreamJson
import kotlinx.io.Source
import kotlin.time.Duration

/**
 * Local upload server discovery, streaming multipart uploads, and file cloning.
 * Uses [kotlinx.io.Source] / [kotlinx.io.files.SystemFileSystem] with zero `java.io.File` leakage.
 */
class UploadService internal constructor(
    private val transport: HttpTransport,
    private val apiKey: String,
    private val maxRetryAfter: Duration,
) {
    /** `GET /upload/server` (idempotent read) */
    suspend fun getUploadServer(): UploadServer {
        val response = transport.get("/upload/server", mapOf("key" to apiKey), isIdempotent = true)
        return DoodStreamJson.parseUploadServer(response, apiKey, maxRetryAfter)
    }

    /** `POST {uploadServerUrl}?{api_key}` (retries ONLY on `429` when [filePart.isReplayable] is true) */
    suspend fun uploadLocalFile(
        uploadServerUrl: String,
        filePart: MultipartFilePart,
        folderId: String? = null,
    ): UploadedFile {
        val cleanServer = Validation.validateHttpUrl(uploadServerUrl, "uploadServerUrl")
        val encodedKey = DoodStreamException.percentEncodeComponent(apiKey)
        val targetUrl = if (cleanServer.contains("?")) {
            "$cleanServer&$encodedKey"
        } else {
            "$cleanServer?$encodedKey"
        }
        val fields = linkedMapOf("api_key" to apiKey)
        if (!folderId.isNullOrBlank()) {
            fields["fld_id"] = folderId.trim()
        }
        val response = transport.postMultipart(targetUrl, fields, filePart)
        return DoodStreamJson.parseUploadedFile(response, apiKey, maxRetryAfter)
    }

    /** Chains `GET /upload/server` + replayable streaming upload from filesystem path via `SystemFileSystem`. */
    suspend fun uploadFileFromPath(
        path: String,
        folderId: String? = null,
        contentType: String = "application/octet-stream",
    ): UploadedFile {
        val part = MultipartFilePart.fromPath(path = path, contentType = contentType)
        val server = getUploadServer()
        return uploadLocalFile(server.url, part, folderId)
    }

    /** Chains `GET /upload/server` + single-use non-replayable streaming upload (never retried on `429`). */
    suspend fun uploadFile(
        source: Source,
        fileName: String,
        folderId: String? = null,
        contentType: String = "application/octet-stream",
    ): UploadedFile {
        val part = MultipartFilePart.fromSource(
            source = source,
            fileName = fileName,
            contentType = contentType,
        )
        val server = getUploadServer()
        return uploadLocalFile(server.url, part, folderId)
    }

    /** Chains `GET /upload/server` + replayable streaming upload (retried on `429` reusing same `uploadServerUrl`). */
    suspend fun uploadFile(
        fileName: String,
        folderId: String? = null,
        contentType: String = "application/octet-stream",
        sourceFactory: () -> Source,
    ): UploadedFile {
        val part = MultipartFilePart.replayable(
            fileName = fileName,
            contentType = contentType,
            sourceFactory = sourceFactory,
        )
        val server = getUploadServer()
        return uploadLocalFile(server.url, part, folderId)
    }

    /** `GET /file/clone` (mutating — never retried on `5xx`, retried on `429`) */
    suspend fun cloneFile(
        fileCode: String,
        folderId: String? = null,
    ): ClonedFile {
        val cleanCode = Validation.requireNonEmpty(fileCode, "fileCode")
        val query = linkedMapOf<String, String?>(
            "key" to apiKey,
            "file_code" to cleanCode,
            "fld_id" to folderId?.trim()?.takeIf { it.isNotEmpty() },
        )
        val response = transport.get("/file/clone", query, isIdempotent = false)
        return DoodStreamJson.parseClonedFile(response, apiKey, maxRetryAfter)
    }

    override fun toString(): String = "UploadService()"
}
