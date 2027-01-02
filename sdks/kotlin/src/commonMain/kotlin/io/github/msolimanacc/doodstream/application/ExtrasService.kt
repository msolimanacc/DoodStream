package io.github.msolimanacc.doodstream.application

import io.github.msolimanacc.doodstream.domain.DoodStreamConfig
import io.github.msolimanacc.doodstream.domain.EmbedUrlOptions
import io.github.msolimanacc.doodstream.domain.SubtitleTrack
import io.github.msolimanacc.doodstream.domain.ValidationException

/**
 * Pure, zero-network URL builders for DoodStream embed extras (posters and remote subtitles).
 */
class ExtrasService(
    embedBaseUrl: String = DoodStreamConfig.DEFAULT_EMBED_BASE_URL,
) {
    val embedBaseUrl: String = Validation.normalizeHttpBaseUrl(embedBaseUrl, "embedBaseUrl")

    private val absoluteUrlRegex = Regex("""^([A-Za-z][A-Za-z0-9+.-]*)://([^/?#]+)(.*)$""")

    /**
     * Extracts and validates the bare file code from a code, `/e/{code}` path, or mirror embed URL.
     * Checks internal whitespace BEFORE URI parsing, rejects `?query`/`#fragment` (even empty trailing `?`/`#`),
     * rejects extra path segments, and rejects non-`/e/` absolute URLs.
     */
    fun extractFileCode(fileCodeOrEmbedPath: String): String {
        val raw = Validation.requireNonEmpty(fileCodeOrEmbedPath, "fileCodeOrEmbedPath")

        // Check internal whitespace BEFORE URI parsing.
        if (raw.any { it.isWhitespace() || it.code < 0x20 || it.code == 0x7F }) {
            throw ValidationException("fileCodeOrEmbedPath", "fileCodeOrEmbedPath must not contain whitespace or control characters.")
        }

        // Reject any query or fragment (even empty trailing '?' or '#').
        if (raw.contains('?') || raw.contains('#')) {
            throw ValidationException("fileCodeOrEmbedPath", "Embed URL or path must not include a query string or fragment.")
        }

        val lower = raw.lowercase()
        val code = when {
            lower.startsWith("http://") || lower.startsWith("https://") || raw.startsWith("//") -> {
                val toParse = if (raw.startsWith("//")) "https:$raw" else raw
                val match = absoluteUrlRegex.matchEntire(toParse)
                    ?: throw ValidationException("fileCodeOrEmbedPath", "Invalid embed URL.")
                val scheme = match.groupValues[1].lowercase()
                val authority = match.groupValues[2]
                val path = match.groupValues[3]
                if ((scheme != "http" && scheme != "https") || authority.isEmpty() || authority.startsWith(":") || authority.endsWith(":")) {
                    throw ValidationException("fileCodeOrEmbedPath", "Invalid embed URL.")
                }
                if (!path.startsWith("/e/")) {
                    throw ValidationException("fileCodeOrEmbedPath", "Embed URL path must start with /e/.")
                }
                path.substring(3)
            }
            raw.contains("://") -> {
                throw ValidationException("fileCodeOrEmbedPath", "Embed URL must use the http or https scheme.")
            }
            raw.startsWith("/e/") -> raw.substring(3)
            raw.startsWith("/") -> {
                throw ValidationException("fileCodeOrEmbedPath", "Relative embed path must start with /e/.")
            }
            else -> raw
        }

        if (code.isEmpty() || code.contains('/')) {
            throw ValidationException("fileCodeOrEmbedPath", "Could not extract a valid file code without extra path segments.")
        }
        return code
    }

    /** Builds `{embedBaseUrl}/e/{code}?c_poster={encoded}`. */
    fun buildRemoteSplashUrl(fileCodeOrEmbedPath: String, posterUrl: String): String {
        val code = extractFileCode(fileCodeOrEmbedPath)
        val cleanPoster = Validation.validateHttpUrl(posterUrl, "posterUrl")
        return "$embedBaseUrl/e/${Validation.encodePathSegment(code)}?c_poster=${Validation.encodeQueryValue(cleanPoster)}"
    }

    /** Builds `{embedBaseUrl}/e/{code}?c1_file={encoded}&c1_label={encoded}&c2_file=...`. */
    fun buildRemoteSubtitlesUrl(fileCodeOrEmbedPath: String, subtitles: List<SubtitleTrack>): String {
        val code = extractFileCode(fileCodeOrEmbedPath)
        if (subtitles.isEmpty()) {
            throw ValidationException("subtitles", "At least one subtitle track is required.")
        }
        val params = buildSubtitleParams(subtitles)
        return "$embedBaseUrl/e/${Validation.encodePathSegment(code)}?${params.joinToString("&")}"
    }

    /** Builds `{embedBaseUrl}/e/{code}?subtitle_json={encoded}`. */
    fun buildRemoteSubtitleJsonUrl(fileCodeOrEmbedPath: String, subtitleJsonUrl: String): String {
        val code = extractFileCode(fileCodeOrEmbedPath)
        val cleanJson = Validation.validateHttpUrl(subtitleJsonUrl, "subtitleJsonUrl")
        return "$embedBaseUrl/e/${Validation.encodePathSegment(code)}?subtitle_json=${Validation.encodeQueryValue(cleanJson)}"
    }

    /**
     * Composes an embed URL combining optional `posterUrl` with either `subtitles` OR `subtitleJsonUrl`.
     * Throws [ValidationException] if both `subtitles` and `subtitleJsonUrl` are supplied simultaneously.
     */
    fun buildEmbedUrl(fileCodeOrEmbedPath: String, options: EmbedUrlOptions): String {
        val code = extractFileCode(fileCodeOrEmbedPath)
        val hasSubs = !options.subtitles.isNullOrEmpty()
        val hasJson = !options.subtitleJsonUrl.isNullOrBlank()
        if (hasSubs && hasJson) {
            throw ValidationException(
                "options",
                "subtitles and subtitleJsonUrl cannot both be specified at the same time.",
            )
        }
        val params = mutableListOf<String>()
        if (!options.posterUrl.isNullOrBlank()) {
            val cleanPoster = Validation.validateHttpUrl(options.posterUrl, "posterUrl")
            params += "c_poster=${Validation.encodeQueryValue(cleanPoster)}"
        }
        if (hasSubs) {
            params += buildSubtitleParams(options.subtitles)
        } else if (hasJson) {
            val cleanJson = Validation.validateHttpUrl(options.subtitleJsonUrl, "subtitleJsonUrl")
            params += "subtitle_json=${Validation.encodeQueryValue(cleanJson)}"
        }
        val base = "$embedBaseUrl/e/${Validation.encodePathSegment(code)}"
        return if (params.isEmpty()) base else "$base?${params.joinToString("&")}"
    }

    private fun buildSubtitleParams(subtitles: List<SubtitleTrack>): List<String> {
        val params = ArrayList<String>(subtitles.size * 2)
        subtitles.forEachIndexed { i, track ->
            val idx = i + 1
            val cleanUrl = Validation.validateHttpUrl(track.fileUrl, "subtitles[$i].fileUrl")
            val cleanLabel = Validation.requireNonEmpty(track.label, "subtitles[$i].label")
            params += "c${idx}_file=${Validation.encodeQueryValue(cleanUrl)}"
            params += "c${idx}_label=${Validation.encodeQueryValue(cleanLabel)}"
        }
        return params
    }

    override fun toString(): String = "ExtrasService(embedBaseUrl=$embedBaseUrl)"
}
