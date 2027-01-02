package io.github.msolimanacc.doodstream.application

import io.github.msolimanacc.doodstream.domain.FileImageItem
import io.github.msolimanacc.doodstream.domain.FileInfoItem
import io.github.msolimanacc.doodstream.domain.FileListItem
import io.github.msolimanacc.doodstream.domain.FileListPage
import io.github.msolimanacc.doodstream.domain.FileStatusItem
import io.github.msolimanacc.doodstream.domain.HttpTransport
import io.github.msolimanacc.doodstream.domain.ValidationException
import io.github.msolimanacc.doodstream.infrastructure.DoodStreamJson
import kotlin.time.Duration

/**
 * File listing, status check, metadata, images, rename, move, and search operations (7 endpoints).
 */
class FileService internal constructor(
    private val transport: HttpTransport,
    private val apiKey: String,
    private val maxRetryAfter: Duration,
) {
    /** `GET /file/list` (idempotent read) */
    suspend fun list(
        page: Int? = null,
        perPage: Int? = null,
        folderId: String? = null,
        created: String? = null,
    ): FileListPage {
        Validation.requirePositive(page, "page")
        Validation.requireRange(perPage, min = 1, max = 200, field = "perPage")
        val cleanCreated = Validation.validateCreatedFilter(created, "created")
        val query = linkedMapOf<String, String?>(
            "key" to apiKey,
            "page" to page?.toString(),
            "per_page" to perPage?.toString(),
            "fld_id" to folderId?.trim()?.takeIf { it.isNotEmpty() },
            "created" to cleanCreated,
        )
        val response = transport.get("/file/list", query, isIdempotent = true)
        return DoodStreamJson.parseFileListPage(response, apiKey, maxRetryAfter)
    }

    /** `GET /file/list` using non-negative integer minutes ago for `created`. */
    suspend fun list(
        page: Int? = null,
        perPage: Int? = null,
        folderId: String? = null,
        createdMinutesAgo: Int,
    ): FileListPage {
        if (createdMinutesAgo < 0) {
            throw ValidationException("createdMinutesAgo", "createdMinutesAgo cannot be negative.")
        }
        return list(
            page = page,
            perPage = perPage,
            folderId = folderId,
            created = createdMinutesAgo.toString(),
        )
    }

    /** `GET /file/check` (idempotent read) */
    suspend fun checkStatus(fileCode: String): List<FileStatusItem> =
        checkStatus(listOf(fileCode))

    /** `GET /file/check` for multiple comma-joined file codes (idempotent read) */
    suspend fun checkStatus(fileCodes: List<String>): List<FileStatusItem> {
        val joined = Validation.requireNonEmptyList(fileCodes, "fileCodes")
        val response = transport.get(
            "/file/check",
            linkedMapOf("key" to apiKey, "file_code" to joined),
            isIdempotent = true,
        )
        return DoodStreamJson.parseFileStatusList(response, apiKey, maxRetryAfter)
    }

    /** `GET /file/info` (idempotent read) */
    suspend fun getInfo(fileCode: String): List<FileInfoItem> =
        getInfo(listOf(fileCode))

    /** `GET /file/info` for multiple comma-joined file codes (idempotent read) */
    suspend fun getInfo(fileCodes: List<String>): List<FileInfoItem> {
        val joined = Validation.requireNonEmptyList(fileCodes, "fileCodes")
        val response = transport.get(
            "/file/info",
            linkedMapOf("key" to apiKey, "file_code" to joined),
            isIdempotent = true,
        )
        return DoodStreamJson.parseFileInfoList(response, apiKey, maxRetryAfter)
    }

    /** `GET /file/image` (idempotent read) */
    suspend fun getImages(fileCode: String): List<FileImageItem> =
        getImages(listOf(fileCode))

    /** `GET /file/image` for multiple comma-joined file codes (idempotent read) */
    suspend fun getImages(fileCodes: List<String>): List<FileImageItem> {
        val joined = Validation.requireNonEmptyList(fileCodes, "fileCodes")
        val response = transport.get(
            "/file/image",
            linkedMapOf("key" to apiKey, "file_code" to joined),
            isIdempotent = true,
        )
        return DoodStreamJson.parseFileImageList(response, apiKey, maxRetryAfter)
    }

    /** `GET /file/rename` (mutating — never retried on `5xx`, retried on `429`) */
    suspend fun rename(fileCode: String, title: String): Boolean {
        val cleanCode = Validation.requireNonEmpty(fileCode, "fileCode")
        val cleanTitle = Validation.requireNonEmpty(title, "title")
        val query = linkedMapOf<String, String?>(
            "key" to apiKey,
            "file_code" to cleanCode,
            "title" to cleanTitle,
        )
        val response = transport.get("/file/rename", query, isIdempotent = false)
        return DoodStreamJson.parseBooleanResult(response, apiKey, maxRetryAfter)
    }

    /** `GET /file/move` (mutating — never retried on `5xx`, retried on `429`) */
    suspend fun move(fileCode: String, folderId: String = "0"): Boolean {
        val cleanCode = Validation.requireNonEmpty(fileCode, "fileCode")
        val cleanFolder = Validation.requireNonEmpty(folderId, "folderId")
        val query = linkedMapOf<String, String?>(
            "key" to apiKey,
            "file_code" to cleanCode,
            "fld_id" to cleanFolder,
        )
        val response = transport.get("/file/move", query, isIdempotent = false)
        return DoodStreamJson.parseBooleanResult(response, apiKey, maxRetryAfter)
    }

    /** `GET /search/videos` (idempotent read) */
    suspend fun searchVideos(searchTerm: String): List<FileListItem> {
        val cleanTerm = Validation.requireNonEmpty(searchTerm, "searchTerm")
        val response = transport.get(
            "/search/videos",
            linkedMapOf("key" to apiKey, "search_term" to cleanTerm),
            isIdempotent = true,
        )
        return DoodStreamJson.parseSearchVideos(response, apiKey, maxRetryAfter)
    }

    override fun toString(): String = "FileService()"
}
