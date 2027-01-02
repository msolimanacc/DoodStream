package io.github.msolimanacc.doodstream.infrastructure

import io.github.msolimanacc.doodstream.domain.AccountInfo
import io.github.msolimanacc.doodstream.domain.AccountStat
import io.github.msolimanacc.doodstream.domain.ApiException
import io.github.msolimanacc.doodstream.domain.AuthenticationException
import io.github.msolimanacc.doodstream.domain.ClonedFile
import io.github.msolimanacc.doodstream.domain.CreatedFolder
import io.github.msolimanacc.doodstream.domain.DmcaItem
import io.github.msolimanacc.doodstream.domain.FileImageItem
import io.github.msolimanacc.doodstream.domain.FileInfoItem
import io.github.msolimanacc.doodstream.domain.FileListItem
import io.github.msolimanacc.doodstream.domain.FileListPage
import io.github.msolimanacc.doodstream.domain.FileStatusItem
import io.github.msolimanacc.doodstream.domain.FolderContents
import io.github.msolimanacc.doodstream.domain.FolderItem
import io.github.msolimanacc.doodstream.domain.HttpResponse
import io.github.msolimanacc.doodstream.domain.NotFoundException
import io.github.msolimanacc.doodstream.domain.RateLimitException
import io.github.msolimanacc.doodstream.domain.RemoteUploadActionResult
import io.github.msolimanacc.doodstream.domain.RemoteUploadAdded
import io.github.msolimanacc.doodstream.domain.RemoteUploadItem
import io.github.msolimanacc.doodstream.domain.RemoteUploadSlots
import io.github.msolimanacc.doodstream.domain.ResponseMetadata
import io.github.msolimanacc.doodstream.domain.UploadServer
import io.github.msolimanacc.doodstream.domain.UploadedFile
import kotlinx.serialization.SerializationException
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlin.time.Duration

/**
 * Pure KMP JSON envelope validator and strict normalizer for all 21 DoodStream API operations.
 */
object DoodStreamJson {
    private val JSON = Json { ignoreUnknownKeys = true }
    private val ASCII_INT_REGEX = Regex("""^[+-]?\d+$""")
    private val OVERRIDE_ALLOWLIST = setOf(401, 403, 404, 429)
    private val AUTH_PHRASES = listOf("invalid key", "invalid api key", "wrong auth")

    data class ParsedEnvelope(
        val root: JsonObject,
        val metadata: ResponseMetadata,
    )

    fun tryReadEnvelopeStatus(body: String?): Int? {
        if (body.isNullOrBlank()) return null
        val trimmed = body.trim()
        if (!trimmed.startsWith("{")) return null
        return try {
            val obj = JSON.parseToJsonElement(trimmed) as? JsonObject ?: return null
            parseStatusCode(obj["status"])
        } catch (_: SerializationException) {
            null
        } catch (_: IllegalArgumentException) {
            null
        }
    }

    /**
     * Resolves the effective HTTP/API status code matching [parseEnvelope]'s override rules:
     * - On HTTP 2xx (or sentinel `<= 0`), valid envelope status overrides HTTP status.
     * - On non-2xx HTTP status (including `3xx`), envelope status overrides ONLY when in `{401, 403, 404, 429}`.
     */
    fun effectiveStatus(response: HttpResponse): Int {
        val httpStatus = response.statusCode
        val envStatus = tryReadEnvelopeStatus(response.body)
        return when {
            httpStatus <= 0 -> envStatus ?: 200
            httpStatus in 200..299 -> envStatus ?: httpStatus
            envStatus != null && envStatus in OVERRIDE_ALLOWLIST -> envStatus
            else -> httpStatus
        }
    }

    fun isRateLimited(response: HttpResponse): Boolean =
        effectiveStatus(response) == 429

    fun capRetryAfter(retryAfter: Duration?, maxRetryAfter: Duration): Duration? {
        if (retryAfter == null) return null
        if (retryAfter.isNegative()) return Duration.ZERO
        val cap = if (maxRetryAfter.isNegative()) Duration.ZERO else maxRetryAfter
        return if (retryAfter > cap) cap else retryAfter
    }

    fun parseEnvelope(
        response: HttpResponse,
        apiKey: String,
        maxRetryAfter: Duration = ApiKeyRedactor.DEFAULT_MAX_RETRY_AFTER,
    ): ParsedEnvelope {
        val body = response.body
        val trimmed = body.trim()
        val cappedRetryAfter = capRetryAfter(response.retryAfter, maxRetryAfter)

        if (trimmed.isEmpty() || !trimmed.startsWith("{")) {
            throw nonJsonError(response, apiKey, cappedRetryAfter)
        }

        val root = try {
            JSON.parseToJsonElement(trimmed) as? JsonObject
        } catch (_: SerializationException) {
            null
        } catch (_: IllegalArgumentException) {
            null
        } ?: throw nonJsonError(response, apiKey, cappedRetryAfter)

        val apiMsg = ApiKeyRedactor.redact(readString(root, "msg"), apiKey)
        val serverTime = readNullableString(root, "server_time")
        val snippet = ApiKeyRedactor.createSnippet(body, apiKey)
        val envStatus = parseStatusCode(root["status"])
        val httpStatus = response.statusCode

        if (envStatus == null) {
            val effectiveStatus = if (httpStatus > 0) httpStatus else 200
            val is2xx = httpStatus <= 0 || httpStatus in 200..299
            val statusMissingOrNull = root["status"].isMissingOrNull()
            if (httpStatus == 401 || httpStatus == 403 ||
                (is2xx && statusMissingOrNull && isAuthFailureMsg(apiMsg))
            ) {
                val msg = apiMsg.ifEmpty { "Authentication failed." }
                throw AuthenticationException(msg, effectiveStatus, apiMsg, serverTime, snippet, apiKey)
            }
            if (httpStatus == 429) {
                throw RateLimitException(
                    firstNonEmpty(apiMsg, snippet, "Too Many Requests"),
                    429, apiMsg, serverTime, snippet, cappedRetryAfter, apiKey,
                )
            }
            if (httpStatus == 404) {
                throw NotFoundException(
                    firstNonEmpty(apiMsg, snippet, "Not Found"),
                    404, apiMsg, serverTime, snippet, apiKey,
                )
            }
            val errMsg = if (snippet.isEmpty()) {
                "Response envelope is missing a valid integer status."
            } else {
                "Response envelope is missing a valid integer status. Body: $snippet"
            }
            throw ApiException(errMsg, effectiveStatus, apiMsg, serverTime, snippet, apiKey)
        }

        // ALL non-2xx HTTP statuses (including 3xx) are treated as non-2xx.
        // Overridden by envelope status ONLY when envelope status is in {401, 403, 404, 429}.
        if (httpStatus > 0 && (httpStatus < 200 || httpStatus >= 300)) {
            val effectiveStatus = if (envStatus in OVERRIDE_ALLOWLIST) envStatus else httpStatus
            throw mapEnvelopeError(effectiveStatus, apiMsg, serverTime, snippet, apiKey, cappedRetryAfter)
        }

        if (envStatus != 200) {
            throw mapEnvelopeError(envStatus, apiMsg, serverTime, snippet, apiKey, cappedRetryAfter)
        }

        return ParsedEnvelope(root, ResponseMetadata(envStatus, apiMsg, serverTime))
    }

    fun parseAccountInfo(response: HttpResponse, apiKey: String, maxRetryAfter: Duration): AccountInfo {
        val root = parseEnvelope(response, apiKey, maxRetryAfter).root
        val r = requireObject(root["result"], apiKey, "account/info result")
        val storageUsed = readLong(r, apiKey, "storage_used")
        var storageLeft: Long? = null
        var isUnlimited = false
        val leftNode = r["storage_left"]
        if (!leftNode.isMissingOrNull()) {
            val prim = leftNode as? JsonPrimitive
            if (prim != null && prim.isString && prim.content.trim().equals("unlimited", ignoreCase = true)) {
                isUnlimited = true
            } else {
                storageLeft = parseLongElement(leftNode, apiKey, "storage_left")
            }
        }
        return AccountInfo(
            email = readString(r, "email"),
            balance = readString(r, "balance"),
            storageUsed = storageUsed,
            storageLeft = storageLeft,
            isStorageUnlimited = isUnlimited,
            premiumExpire = readNullableString(r, "premim_expire", "premium_expire"),
        )
    }

    fun parseAccountStats(response: HttpResponse, apiKey: String, maxRetryAfter: Duration): List<AccountStat> {
        val res = parseEnvelope(response, apiKey, maxRetryAfter).root["result"]
        if (res.isMissingOrNull()) return emptyList()
        if (res is JsonObject) {
            if (res.isEmpty()) return emptyList()
            val snippet = ApiKeyRedactor.createSnippet(res.toString(), apiKey)
            throw ApiException("Unexpected non-empty object for account/stats result.", 200, "", null, snippet, apiKey)
        }
        val arr = requireArray(res, apiKey, "account/stats result")
        return arr.map { item ->
            val obj = requireObject(item, apiKey, "account stat")
            AccountStat(
                day = readString(obj, "day"),
                views = readLong(obj, apiKey, "views"),
                downloads = readLong(obj, apiKey, "downloads"),
                profitViews = readString(obj, "profit_views"),
                profitTotal = readString(obj, "profit_total"),
            )
        }
    }

    fun parseDmcaList(response: HttpResponse, apiKey: String, maxRetryAfter: Duration): List<DmcaItem> {
        val res = parseEnvelope(response, apiKey, maxRetryAfter).root["result"]
        if (res.isMissingOrNull()) return emptyList()
        return requireArray(res, apiKey, "dmca/list result").map { item ->
            val obj = requireObject(item, apiKey, "dmca item")
            DmcaItem(
                fileCode = readString(obj, "file_code", "filecode"),
                folderId = readString(obj, "fld_id", "folder_id"),
                reportedOn = readString(obj, "reported_on"),
                disabledOn = readString(obj, "disabled_on"),
                protectedEmbed = readString(obj, "protected_embed"),
                protectedDownload = readString(obj, "protected_download", "protected_dl"),
            )
        }
    }

    fun parseUploadServer(response: HttpResponse, apiKey: String, maxRetryAfter: Duration): UploadServer {
        val root = parseEnvelope(response, apiKey, maxRetryAfter).root
        val url = readString(root, "result").trim()
        if (url.isEmpty()) {
            throw ApiException("upload/server returned an empty upload server URL.", 200, "", null, "", apiKey)
        }
        return UploadServer(url = url)
    }

    fun parseUploadedFile(response: HttpResponse, apiKey: String, maxRetryAfter: Duration): UploadedFile {
        val res = parseEnvelope(response, apiKey, maxRetryAfter).root["result"]
        val obj = when {
            res is JsonArray && res.isNotEmpty() -> requireObject(res[0], apiKey, "upload result[0]")
            res is JsonObject -> res
            else -> throw ApiException(
                "upload returned an empty or invalid result.",
                200, "", null, ApiKeyRedactor.createSnippet(response.body, apiKey), apiKey,
            )
        }
        return UploadedFile(
            downloadUrl = readString(obj, "download_url"),
            singleImg = readString(obj, "single_img"),
            status = readInt(obj, apiKey, "status", default = 200),
            fileCode = readString(obj, "filecode", "file_code"),
            splashImg = readString(obj, "splash_img"),
            canPlay = readBoolean(obj, "canplay"),
            size = readLong(obj, apiKey, "size"),
            length = readLong(obj, apiKey, "length"),
            uploaded = readString(obj, "uploaded"),
            protectedEmbed = readString(obj, "protected_embed"),
            protectedDownload = readString(obj, "protected_dl", "protected_download"),
            title = readString(obj, "title"),
        )
    }

    fun parseClonedFile(response: HttpResponse, apiKey: String, maxRetryAfter: Duration): ClonedFile {
        val obj = requireObject(parseEnvelope(response, apiKey, maxRetryAfter).root["result"], apiKey, "file/clone result")
        return ClonedFile(
            embedUrl = readString(obj, "embed_url"),
            downloadUrl = readString(obj, "download_url"),
            protectedDownload = readString(obj, "protected_download", "protected_dl"),
            protectedEmbed = readString(obj, "protected_embed"),
            fileCode = readString(obj, "filecode", "file_code"),
        )
    }

    fun parseRemoteUploadAdded(response: HttpResponse, apiKey: String, maxRetryAfter: Duration): RemoteUploadAdded {
        val root = parseEnvelope(response, apiKey, maxRetryAfter).root
        val obj = requireObject(root["result"], apiKey, "upload/url result")
        return RemoteUploadAdded(
            fileCode = readString(obj, "filecode", "file_code"),
            newTitle = readString(root, "new_title"),
            totalSlots = readLong(root, apiKey, "total_slots"),
            usedSlots = readLong(root, apiKey, "used_slots"),
        )
    }

    fun parseRemoteUploadList(response: HttpResponse, apiKey: String, maxRetryAfter: Duration): List<RemoteUploadItem> {
        val res = parseEnvelope(response, apiKey, maxRetryAfter).root["result"]
        if (res.isMissingOrNull()) return emptyList()
        return requireArray(res, apiKey, "urlupload list result").map { item ->
            val obj = requireObject(item, apiKey, "remote upload item")
            RemoteUploadItem(
                bytesTotal = readLong(obj, apiKey, "bytes_total"),
                created = readString(obj, "created"),
                remoteUrl = readString(obj, "remote_url"),
                status = readString(obj, "status"),
                fileCode = readString(obj, "file_code", "filecode"),
                bytesDownloaded = readLong(obj, apiKey, "bytes_downloaded"),
                folderId = readString(obj, "folder_id", "fld_id"),
            )
        }
    }

    fun parseRemoteUploadSlots(response: HttpResponse, apiKey: String, maxRetryAfter: Duration): RemoteUploadSlots {
        val root = parseEnvelope(response, apiKey, maxRetryAfter).root
        return RemoteUploadSlots(
            totalSlots = readLong(root, apiKey, "total_slots"),
            usedSlots = readLong(root, apiKey, "used_slots"),
        )
    }

    fun parseRemoteUploadActionResult(
        response: HttpResponse,
        apiKey: String,
        maxRetryAfter: Duration,
    ): RemoteUploadActionResult {
        val meta = parseEnvelope(response, apiKey, maxRetryAfter).metadata
        return RemoteUploadActionResult(msg = meta.msg, status = meta.status, serverTime = meta.serverTime)
    }

    fun parseCreatedFolder(response: HttpResponse, apiKey: String, maxRetryAfter: Duration): CreatedFolder {
        val obj = requireObject(parseEnvelope(response, apiKey, maxRetryAfter).root["result"], apiKey, "folder/create result")
        return CreatedFolder(folderId = readString(obj, "fld_id", "folder_id"))
    }

    fun parseBooleanResult(response: HttpResponse, apiKey: String, maxRetryAfter: Duration): Boolean {
        val res = parseEnvelope(response, apiKey, maxRetryAfter).root["result"]
        return parseBooleanElement(res)
    }

    fun parseFolderContents(response: HttpResponse, apiKey: String, maxRetryAfter: Duration): FolderContents {
        val obj = requireObject(parseEnvelope(response, apiKey, maxRetryAfter).root["result"], apiKey, "folder/list result")
        val foldersEl = obj["folders"]
        val filesEl = obj["files"]

        val folders = if (foldersEl.isMissingOrNull()) {
            emptyList()
        } else {
            requireArray(foldersEl, apiKey, "folder/list folders").map { item ->
                val f = requireObject(item, apiKey, "folder item")
                FolderItem(
                    name = readString(f, "name"),
                    code = readString(f, "code"),
                    folderId = readString(f, "fld_id", "folder_id"),
                )
            }
        }
        val files = if (filesEl.isMissingOrNull()) {
            emptyList()
        } else {
            requireArray(filesEl, apiKey, "folder/list files").map { parseFileListItem(it, apiKey) }
        }
        return FolderContents(folders = folders, files = files)
    }

    fun parseFileListPage(response: HttpResponse, apiKey: String, maxRetryAfter: Duration): FileListPage {
        val obj = requireObject(parseEnvelope(response, apiKey, maxRetryAfter).root["result"], apiKey, "file/list result")
        val filesEl = obj["files"]
        val files = if (filesEl.isMissingOrNull()) {
            emptyList()
        } else {
            requireArray(filesEl, apiKey, "file/list files").map { parseFileListItem(it, apiKey) }
        }
        return FileListPage(
            totalPages = readInt(obj, apiKey, "total_pages"),
            resultsTotal = readLong(obj, apiKey, "results_total"),
            results = readInt(obj, apiKey, "results"),
            files = files,
        )
    }

    fun parseFileStatusList(response: HttpResponse, apiKey: String, maxRetryAfter: Duration): List<FileStatusItem> {
        val res = parseEnvelope(response, apiKey, maxRetryAfter).root["result"]
        if (res.isMissingOrNull()) return emptyList()
        return requireArray(res, apiKey, "file/check result").map { item ->
            val obj = requireObject(item, apiKey, "file status item")
            FileStatusItem(
                status = readString(obj, "status"),
                fileCode = readString(obj, "filecode", "file_code"),
            )
        }
    }

    fun parseFileInfoList(response: HttpResponse, apiKey: String, maxRetryAfter: Duration): List<FileInfoItem> {
        val res = parseEnvelope(response, apiKey, maxRetryAfter).root["result"]
        if (res.isMissingOrNull()) return emptyList()
        return requireArray(res, apiKey, "file/info result").map { item ->
            val obj = requireObject(item, apiKey, "file info item")
            FileInfoItem(
                singleImg = readString(obj, "single_img"),
                status = readInt(obj, apiKey, "status", default = 200),
                fileCode = readString(obj, "filecode", "file_code"),
                splashImg = readString(obj, "splash_img"),
                canPlay = readBoolean(obj, "canplay"),
                size = readLong(obj, apiKey, "size"),
                views = readLong(obj, apiKey, "views"),
                length = readLong(obj, apiKey, "length"),
                uploaded = readString(obj, "uploaded"),
                lastView = readNullableString(obj, "last_view"),
                protectedEmbed = readString(obj, "protected_embed"),
                protectedDownload = readString(obj, "protected_dl", "protected_download"),
                title = readString(obj, "title"),
            )
        }
    }

    fun parseFileImageList(response: HttpResponse, apiKey: String, maxRetryAfter: Duration): List<FileImageItem> {
        val res = parseEnvelope(response, apiKey, maxRetryAfter).root["result"]
        if (res.isMissingOrNull()) return emptyList()
        return requireArray(res, apiKey, "file/image result").map { item ->
            val obj = requireObject(item, apiKey, "file image item")
            FileImageItem(
                status = readInt(obj, apiKey, "status", default = 200),
                fileCode = readString(obj, "filecode", "file_code"),
                title = readString(obj, "title"),
                singleImg = readString(obj, "single_img"),
                thumbImg = readString(obj, "thumb_img"),
                splashImg = readString(obj, "splash_img"),
            )
        }
    }

    fun parseSearchVideos(response: HttpResponse, apiKey: String, maxRetryAfter: Duration): List<FileListItem> {
        val res = parseEnvelope(response, apiKey, maxRetryAfter).root["result"]
        if (res.isMissingOrNull()) return emptyList()
        if (res is JsonArray) {
            return res.map { parseFileListItem(it, apiKey) }
        }
        if (res is JsonObject && res.isEmpty()) return emptyList()
        if (res is JsonPrimitive && res.isString) {
            val normalized = res.content.trim().lowercase()
            if (normalized.isEmpty() || normalized == "true" || normalized == "false") {
                return emptyList()
            }
        }
        val snippet = ApiKeyRedactor.createSnippet(res.toString(), apiKey)
        throw ApiException(
            "Unexpected search/videos result value. Body: $snippet",
            200, "", null, snippet, apiKey,
        )
    }

    private fun parseFileListItem(el: JsonElement, apiKey: String): FileListItem {
        val obj = requireObject(el, apiKey, "file list item")
        return FileListItem(
            downloadUrl = readString(obj, "download_url"),
            singleImg = readString(obj, "single_img"),
            fileCode = readString(obj, "file_code", "filecode"),
            canPlay = readBoolean(obj, "canplay"),
            length = readLong(obj, apiKey, "length"),
            views = readLong(obj, apiKey, "views"),
            uploaded = readString(obj, "uploaded"),
            isPublic = readBoolean(obj, "public"),
            folderId = readString(obj, "fld_id", "folder_id"),
            title = readString(obj, "title"),
        )
    }

    private fun nonJsonError(
        response: HttpResponse,
        apiKey: String,
        retryAfter: Duration?,
    ): ApiException {
        val status = response.statusCode
        val snippet = ApiKeyRedactor.createSnippet(response.body, apiKey)
        return when (status) {
            401, 403 -> AuthenticationException(
                if (snippet.isEmpty()) "HTTP $status authentication failed." else "HTTP $status authentication failed: $snippet",
                status, "", null, snippet, apiKey,
            )
            404 -> NotFoundException(
                if (snippet.isEmpty()) "HTTP 404 Not Found." else "HTTP 404 Not Found: $snippet",
                404, "", null, snippet, apiKey,
            )
            429 -> RateLimitException(
                if (snippet.isEmpty()) "HTTP 429 Too Many Requests." else "HTTP 429 Too Many Requests: $snippet",
                429, "", null, snippet, retryAfter, apiKey,
            )
            else -> ApiException(
                if (snippet.isEmpty()) "HTTP $status non-JSON response." else "HTTP $status non-JSON response: $snippet",
                status, "", null, snippet, apiKey,
            )
        }
    }

    private fun mapEnvelopeError(
        status: Int,
        apiMsg: String,
        serverTime: String?,
        snippet: String,
        apiKey: String,
        retryAfter: Duration?,
    ): ApiException {
        val message = when (status) {
            401, 403 -> firstNonEmpty(apiMsg, snippet, "Authentication failed.")
            404 -> firstNonEmpty(apiMsg, snippet, "Not Found")
            429 -> firstNonEmpty(apiMsg, snippet, "Too Many Requests")
            else -> firstNonEmpty(apiMsg, snippet, "API error (status $status).")
        }
        return when (status) {
            401, 403 -> AuthenticationException(message, status, apiMsg, serverTime, snippet, apiKey)
            404 -> NotFoundException(message, 404, apiMsg, serverTime, snippet, apiKey)
            429 -> RateLimitException(message, 429, apiMsg, serverTime, snippet, retryAfter, apiKey)
            else -> ApiException(message, status, apiMsg, serverTime, snippet, apiKey)
        }
    }

    private fun isAuthFailureMsg(apiMsg: String): Boolean {
        val lower = apiMsg.trim().lowercase()
        return AUTH_PHRASES.any { lower.contains(it) }
    }

    private fun parseStatusCode(el: JsonElement?): Int? {
        val prim = el as? JsonPrimitive ?: return null
        if (prim is JsonNull) return null
        if (prim.booleanOrNull != null) return null
        val text = prim.content.trim()
        if (!ASCII_INT_REGEX.matches(text)) return null
        return text.toIntOrNull()
    }

    private fun requireObject(el: JsonElement?, apiKey: String, label: String): JsonObject {
        if (el is JsonObject) return el
        val snippet = ApiKeyRedactor.createSnippet(el?.toString(), apiKey)
        throw ApiException("Expected JSON object for $label.", 200, "", null, snippet, apiKey)
    }

    private fun requireArray(el: JsonElement?, apiKey: String, label: String): JsonArray {
        if (el is JsonArray) return el
        val snippet = ApiKeyRedactor.createSnippet(el?.toString(), apiKey)
        throw ApiException("Expected JSON array for $label.", 200, "", null, snippet, apiKey)
    }

    private fun readString(obj: JsonObject, vararg keys: String): String {
        for (k in keys) {
            val el = obj[k] ?: continue
            if (el is JsonNull) continue
            val prim = el as? JsonPrimitive ?: continue
            return prim.content
        }
        return ""
    }

    private fun readNullableString(obj: JsonObject, vararg keys: String): String? {
        for (k in keys) {
            val el = obj[k] ?: continue
            if (el is JsonNull) continue
            val prim = el as? JsonPrimitive ?: continue
            val value = prim.content
            if (value.isNotEmpty()) return value
        }
        return null
    }

    private fun readLong(obj: JsonObject, apiKey: String, key: String, default: Long = 0L): Long {
        val el = obj[key]
        if (el.isMissingOrNull()) return default
        return parseLongElement(el, apiKey, key)
    }

    private fun readInt(obj: JsonObject, apiKey: String, key: String, default: Int = 0): Int {
        val value = readLong(obj, apiKey, key, default.toLong())
        if (value < Int.MIN_VALUE || value > Int.MAX_VALUE) {
            throw ApiException("Integer overflow for field $key.", 200, "", null, "", apiKey)
        }
        return value.toInt()
    }

    private fun parseLongElement(el: JsonElement?, apiKey: String, key: String): Long {
        val prim = el as? JsonPrimitive
            ?: throw ApiException("Expected integer for field $key.", 200, "", null, "", apiKey)
        if (prim.booleanOrNull != null) {
            throw ApiException("Expected integer for field $key, got boolean.", 200, "", null, "", apiKey)
        }
        val text = prim.content.trim()
        if (ASCII_INT_REGEX.matches(text)) {
            return text.toLongOrNull()
                ?: throw ApiException("Integer overflow for field $key.", 200, "", null, "", apiKey)
        }
        val snippet = ApiKeyRedactor.createSnippet(text, apiKey)
        throw ApiException("Expected integer for field $key.", 200, "", null, snippet, apiKey)
    }

    private fun readBoolean(obj: JsonObject, key: String): Boolean = parseBooleanElement(obj[key])

    private fun parseBooleanElement(el: JsonElement?): Boolean {
        val prim = el as? JsonPrimitive ?: return false
        if (prim is JsonNull) return false
        prim.booleanOrNull?.let { return it }
        return when (prim.content.trim().lowercase()) {
            "true", "1", "yes" -> true
            else -> false
        }
    }

    private fun JsonElement?.isMissingOrNull(): Boolean = this == null || this is JsonNull

    private fun firstNonEmpty(vararg candidates: String): String =
        candidates.firstOrNull { it.isNotBlank() } ?: ""
}
