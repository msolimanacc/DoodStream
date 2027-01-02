package io.github.msolimanacc.doodstream.infrastructure

import io.github.msolimanacc.doodstream.domain.DoodStreamException
import kotlin.math.roundToLong
import kotlin.time.Duration
import kotlin.time.Duration.Companion.hours
import kotlin.time.Duration.Companion.milliseconds

/**
 * Pure KMP utility for API-key redaction, snippet truncation, RFC 7578 multipart escaping,
 * and `Retry-After` parsing (delta-seconds and RFC 1123 HTTP-date).
 */
object ApiKeyRedactor {
    const val REDACTED_VALUE: String = DoodStreamException.REDACTED_MARKER
    const val DEFAULT_SNIPPET_MAX_LEN: Int = 300
    val DEFAULT_MAX_RETRY_AFTER: Duration = 1.hours

    private val ASCII_NUMBER_REGEX = Regex("""^[+-]?(?:\d+(?:\.\d*)?|\.\d+)(?:[eE][+-]?\d+)?$""")
    private val WHITESPACE_REGEX = Regex("""\s+""")
    private val IMF_FIXDATE_REGEX = Regex(
        """^(?:Mon|Tue|Wed|Thu|Fri|Sat|Sun),\s+(\d{1,2})\s+(Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)\s+(\d{4})\s+(\d{2}):(\d{2}):(\d{2})\s+(?:GMT|UTC)$""",
    )

    private val MONTH_MAP = mapOf(
        "Jan" to 1, "Feb" to 2, "Mar" to 3, "Apr" to 4,
        "May" to 5, "Jun" to 6, "Jul" to 7, "Aug" to 8,
        "Sep" to 9, "Oct" to 10, "Nov" to 11, "Dec" to 12,
    )

    fun redact(input: String?, apiKey: String? = null): String =
        DoodStreamException.redact(input, apiKey)

    /**
     * Redacts sensitive key material FIRST, normalizes whitespace, then truncates to [maxLen] characters.
     */
    fun createSnippet(body: String?, apiKey: String? = null, maxLen: Int = DEFAULT_SNIPPET_MAX_LEN): String {
        if (body.isNullOrBlank()) return ""
        val limit = if (maxLen > 0) maxLen else DEFAULT_SNIPPET_MAX_LEN
        val redacted = WHITESPACE_REGEX.replace(redact(body, apiKey).trim(), " ")
        if (redacted.isEmpty()) return ""
        if (redacted.length <= limit) return redacted
        return redacted.substring(0, limit) + "..."
    }

    /**
     * Strips ASCII control chars (`0x00..0x1F`, `0x7F`, including CR/LF) and escapes `\` BEFORE `"`
     * for RFC 7578 `Content-Disposition` filenames.
     */
    fun escapeMultipartFilename(fileName: String?): String {
        if (fileName.isNullOrEmpty()) return "upload.bin"
        val cleaned = stripControlChars(fileName)
        if (cleaned.isEmpty()) return "upload.bin"
        return cleaned
            .replace("\\", "\\\\")
            .replace("\"", "\\\"")
    }

    /**
     * Strips ASCII control chars (`0x00..0x1F`, `0x7F`, including CR/LF) from MIME header values.
     */
    fun sanitizeHeaderValue(value: String?, fallback: String): String {
        if (value.isNullOrEmpty()) return fallback
        val cleaned = stripControlChars(value).trim()
        return cleaned.ifEmpty { fallback }
    }

    /**
     * Strips CR and LF characters from multipart form field values.
     */
    fun stripCrLf(value: String?): String {
        if (value.isNullOrEmpty()) return ""
        return value.replace("\r", "").replace("\n", "")
    }

    /**
     * Strips all ASCII control characters (`0x00..0x1F` and `0x7F`).
     */
    fun stripControlChars(value: String): String {
        val sb = StringBuilder(value.length)
        for (ch in value) {
            val code = ch.code
            if (code >= 0x20 && code != 0x7F) {
                sb.append(ch)
            }
        }
        return sb.toString()
    }

    /**
     * Parses HTTP `Retry-After` as pure ASCII delta-seconds or IMF-fixdate (RFC 1123 GMT/UTC).
     * Rejects `NaN`, `Inf`/`Infinity`, `-Inf`/`-Infinity`, and non-ASCII digits.
     * Negative values clamp to [Duration.ZERO]; values above [maxRetryAfter] clamp to [maxRetryAfter].
     */
    fun parseRetryAfter(
        headerValue: String?,
        nowEpochMillis: Long,
        maxRetryAfter: Duration = DEFAULT_MAX_RETRY_AFTER,
    ): Duration? {
        if (headerValue.isNullOrBlank()) return null
        val trimmed = headerValue.trim()
        val cap = if (maxRetryAfter.isNegative()) Duration.ZERO else maxRetryAfter

        if (ASCII_NUMBER_REGEX.matches(trimmed)) {
            val seconds = trimmed.toDoubleOrNull()
            if (seconds == null || !seconds.isFinite()) {
                return if (trimmed.startsWith("-")) Duration.ZERO else cap
            }
            if (seconds <= 0.0) return Duration.ZERO
            val capMillis = cap.inWholeMilliseconds.toDouble()
            val millis = seconds * 1000.0
            if (!millis.isFinite() || millis >= capMillis) return cap
            val rounded = millis.roundToLong()
            if (rounded <= 0L) return Duration.ZERO
            val parsed = rounded.milliseconds
            return if (parsed > cap) cap else parsed
        }

        val match = IMF_FIXDATE_REGEX.matchEntire(trimmed) ?: return null
        val day = match.groupValues[1].toIntOrNull() ?: return null
        val month = MONTH_MAP[match.groupValues[2]] ?: return null
        val year = match.groupValues[3].toIntOrNull() ?: return null
        val hour = match.groupValues[4].toIntOrNull() ?: return null
        val minute = match.groupValues[5].toIntOrNull() ?: return null
        val second = match.groupValues[6].toIntOrNull() ?: return null

        if (!isValidCalendarDateTime(year, month, day, hour, minute, second)) return null
        val targetMillis = civilToEpochMillis(year, month, day, hour, minute, second)
        val deltaMillis = targetMillis - nowEpochMillis
        if (deltaMillis <= 0L) return Duration.ZERO
        val delta = deltaMillis.milliseconds
        return if (delta > cap) cap else delta
    }

    internal fun isLeapYear(year: Int): Boolean =
        (year % 4 == 0 && year % 100 != 0) || (year % 400 == 0)

    internal fun daysInMonth(year: Int, month: Int): Int = when (month) {
        1, 3, 5, 7, 8, 10, 12 -> 31
        4, 6, 9, 11 -> 30
        2 -> if (isLeapYear(year)) 29 else 28
        else -> 0
    }

    internal fun isValidCalendarDateTime(
        year: Int,
        month: Int,
        day: Int,
        hour: Int,
        minute: Int,
        second: Int,
    ): Boolean {
        if (year < 1 || month !in 1..12) return false
        if (day !in 1..daysInMonth(year, month)) return false
        return hour in 0..23 && minute in 0..59 && second in 0..59
    }

    // Howard Hinnant's civil-to-days algorithm (UTC, pure integer arithmetic).
    private fun civilToEpochMillis(
        year: Int,
        month: Int,
        day: Int,
        hour: Int,
        minute: Int,
        second: Int,
    ): Long {
        val y = if (month <= 2) year - 1 else year
        val era = (if (y >= 0) y else y - 399) / 400
        val yoe = y - era * 400
        val doy = (153 * (month + if (month > 2) -3 else 9) + 2) / 5 + day - 1
        val doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        val days = era.toLong() * 146097L + doe - 719468L
        val epochSeconds = days * 86400L + hour * 3600L + minute * 60L + second
        return epochSeconds * 1000L
    }
}
