package io.github.msolimanacc.doodstream.application

import io.github.msolimanacc.doodstream.domain.CreatedFolder
import io.github.msolimanacc.doodstream.domain.FolderContents
import io.github.msolimanacc.doodstream.domain.HttpTransport
import io.github.msolimanacc.doodstream.infrastructure.DoodStreamJson
import kotlin.time.Duration

/**
 * Folder creation, renaming, and listing operations.
 */
class FolderService internal constructor(
    private val transport: HttpTransport,
    private val apiKey: String,
    private val maxRetryAfter: Duration,
) {
    /** `GET /folder/create` (mutating — never retried on `5xx`, retried on `429`) */
    suspend fun create(
        name: String,
        parentId: String? = null,
    ): CreatedFolder {
        val cleanName = Validation.requireNonEmpty(name, "name")
        val query = linkedMapOf<String, String?>(
            "key" to apiKey,
            "name" to cleanName,
            "parent_id" to parentId?.trim()?.takeIf { it.isNotEmpty() },
        )
        val response = transport.get("/folder/create", query, isIdempotent = false)
        return DoodStreamJson.parseCreatedFolder(response, apiKey, maxRetryAfter)
    }

    /** `GET /folder/rename` (mutating — never retried on `5xx`, retried on `429`) */
    suspend fun rename(
        folderId: String,
        name: String,
    ): Boolean {
        val cleanId = Validation.requireNonEmpty(folderId, "folderId")
        val cleanName = Validation.requireNonEmpty(name, "name")
        val query = linkedMapOf<String, String?>(
            "key" to apiKey,
            "fld_id" to cleanId,
            "name" to cleanName,
        )
        val response = transport.get("/folder/rename", query, isIdempotent = false)
        return DoodStreamJson.parseBooleanResult(response, apiKey, maxRetryAfter)
    }

    /** `GET /folder/list` (idempotent read) */
    suspend fun list(
        folderId: String = "0",
        onlyFolders: Boolean? = null,
    ): FolderContents {
        val cleanId = Validation.requireNonEmpty(folderId, "folderId")
        val query = linkedMapOf<String, String?>(
            "key" to apiKey,
            "fld_id" to cleanId,
            "only_folders" to onlyFolders?.let { if (it) "1" else "0" },
        )
        val response = transport.get("/folder/list", query, isIdempotent = true)
        return DoodStreamJson.parseFolderContents(response, apiKey, maxRetryAfter)
    }

    override fun toString(): String = "FolderService()"
}
