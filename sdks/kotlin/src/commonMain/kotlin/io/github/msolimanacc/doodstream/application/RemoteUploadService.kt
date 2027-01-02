package io.github.msolimanacc.doodstream.application

import io.github.msolimanacc.doodstream.domain.HttpTransport
import io.github.msolimanacc.doodstream.domain.RemoteUploadActionResult
import io.github.msolimanacc.doodstream.domain.RemoteUploadAdded
import io.github.msolimanacc.doodstream.domain.RemoteUploadItem
import io.github.msolimanacc.doodstream.domain.RemoteUploadSlots
import io.github.msolimanacc.doodstream.domain.ValidationException
import io.github.msolimanacc.doodstream.infrastructure.DoodStreamJson
import kotlin.time.Duration

/**
 * Remote URL upload queuing, listing, status, slots, and queue action operations.
 */
class RemoteUploadService internal constructor(
    private val transport: HttpTransport,
    private val apiKey: String,
    private val maxRetryAfter: Duration,
) {
    /** `GET /upload/url` (mutating — never retried on `5xx`, retried on `429`) */
    suspend fun add(
        url: String,
        folderId: String? = null,
        newTitle: String? = null,
    ): RemoteUploadAdded {
        val cleanUrl = Validation.validateHttpUrl(url, "url")
        val query = linkedMapOf<String, String?>(
            "key" to apiKey,
            "url" to cleanUrl,
            "fld_id" to folderId?.trim()?.takeIf { it.isNotEmpty() },
            "new_title" to newTitle?.trim()?.takeIf { it.isNotEmpty() },
        )
        val response = transport.get("/upload/url", query, isIdempotent = false)
        return DoodStreamJson.parseRemoteUploadAdded(response, apiKey, maxRetryAfter)
    }

    /** `GET /urlupload/list` (idempotent read) */
    suspend fun list(): List<RemoteUploadItem> {
        val response = transport.get("/urlupload/list", mapOf("key" to apiKey), isIdempotent = true)
        return DoodStreamJson.parseRemoteUploadList(response, apiKey, maxRetryAfter)
    }

    /** `GET /urlupload/status` (idempotent read) */
    suspend fun getStatus(fileCode: String): List<RemoteUploadItem> {
        val cleanCode = Validation.requireNonEmpty(fileCode, "fileCode")
        val response = transport.get(
            "/urlupload/status",
            linkedMapOf("key" to apiKey, "file_code" to cleanCode),
            isIdempotent = true,
        )
        return DoodStreamJson.parseRemoteUploadList(response, apiKey, maxRetryAfter)
    }

    /** `GET /urlupload/slots` (idempotent read) */
    suspend fun getSlots(): RemoteUploadSlots {
        val response = transport.get("/urlupload/slots", mapOf("key" to apiKey), isIdempotent = true)
        return DoodStreamJson.parseRemoteUploadSlots(response, apiKey, maxRetryAfter)
    }

    /** `GET /urlupload/actions` (mutating — never retried on `5xx`, retried on `429`) */
    suspend fun performActions(
        restartErrors: Boolean = false,
        clearErrors: Boolean = false,
        clearAll: Boolean = false,
        deleteCode: String? = null,
    ): RemoteUploadActionResult {
        val cleanDelete = deleteCode?.trim()?.takeIf { it.isNotEmpty() }
        if (!restartErrors && !clearErrors && !clearAll && cleanDelete == null) {
            throw ValidationException(
                "actions",
                "At least one remote upload action (restartErrors, clearErrors, clearAll, or deleteCode) is required.",
            )
        }
        val query = linkedMapOf<String, String?>("key" to apiKey)
        if (restartErrors) query["restart_errors"] = "1"
        if (clearErrors) query["clear_errors"] = "1"
        if (clearAll) query["clear_all"] = "1"
        if (cleanDelete != null) query["delete_code"] = cleanDelete
        val response = transport.get("/urlupload/actions", query, isIdempotent = false)
        return DoodStreamJson.parseRemoteUploadActionResult(response, apiKey, maxRetryAfter)
    }

    suspend fun restartErrors(): RemoteUploadActionResult =
        performActions(restartErrors = true)

    suspend fun clearErrors(): RemoteUploadActionResult =
        performActions(clearErrors = true)

    suspend fun clearAll(): RemoteUploadActionResult =
        performActions(clearAll = true)

    suspend fun deleteTransfer(fileCode: String): RemoteUploadActionResult =
        performActions(deleteCode = Validation.requireNonEmpty(fileCode, "fileCode"))

    override fun toString(): String = "RemoteUploadService()"
}
