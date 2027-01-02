package io.github.msolimanacc.doodstream.application

import io.github.msolimanacc.doodstream.domain.DoodStreamException
import io.github.msolimanacc.doodstream.domain.ValidationException
import io.github.msolimanacc.doodstream.infrastructure.ApiKeyRedactor

/**
 * Pure KMP input validators and URL/percent-encoding helpers (zero `java.net.URI` / `java.time` leakage).
 */
object Validation {
    private val DATE_ONLY_REGEX = Regex("""^(\d{4})-(\d{2})-(\d{2})$""")
    private val DATE_TIME_REGEX = Regex("""^(\d{4})-(\d{2})-(\d{2}) (\d{2}):(\d{2}):(\d{2})$""")
    private val ASCII_DIGITS_REGEX = Regex("""^\d+$""")
    private val HTTP_URL_HOST_REGEX = Regex("""^([A-Za-z][A-Za-z0-9+.-]*)://([^/?#\s]+)(.*)$""")

    fun requireNonEmpty(value: String?, field: String): String {
        if (value == null || value.isBlank()) {
            throw ValidationException(field, "$field is required and cannot be empty or whitespace.")
        }
        return value.trim()
    }

    fun requirePositive(value: Int?, field: String): Int? {
        if (value != null && value < 1) {
            throw ValidationException(field, "$field must be >= 1.")
        }
        return value
    }

    fun requireRange(value: Int?, min: Int, max: Int, field: String): Int? {
        if (value != null && value !in min..max) {
            throw ValidationException(field, "$field must be between $min and $max.")
        }
        return value
    }

    fun requireNonEmptyList(values: List<String>?, field: String): String {
        if (values.isNullOrEmpty()) {
            throw ValidationException(field, "$field must contain at least one value.")
        }
        return values.joinToString(",") { requireNonEmpty(it, field) }
    }

    fun validateHttpUrl(value: String?, field: String): String {
        val trimmed = requireNonEmpty(value, field)
        if (trimmed.any { it.isWhitespace() || it.code < 0x20 || it.code == 0x7F }) {
            throw ValidationException(field, "$field must be a valid HTTP/HTTPS URL without whitespace or control characters.")
        }
        val match = HTTP_URL_HOST_REGEX.matchEntire(trimmed)
            ?: throw ValidationException(field, "$field must be a valid http:// or https:// URL.")
        val scheme = match.groupValues[1].lowercase()
        val authority = match.groupValues[2]
        if (scheme != "http" && scheme != "https") {
            throw ValidationException(field, "$field must use the http or https scheme.")
        }
        if (authority.isEmpty() || authority.startsWith(":") || authority.endsWith(":")) {
            throw ValidationException(field, "$field must include a valid host.")
        }
        return trimmed
    }

    fun normalizeHttpBaseUrl(value: String?, field: String): String {
        val valid = validateHttpUrl(value, field)
        if ('?' in valid || '#' in valid) {
            throw ValidationException(field, "$field must not include a query string or fragment.")
        }
        var end = valid.length
        while (end > 0 && valid[end - 1] == '/') {
            end--
        }
        return valid.substring(0, end)
    }

    fun validateDateOnly(value: String?, field: String): String? {
        if (value == null) return null
        val trimmed = requireNonEmpty(value, field)
        val match = DATE_ONLY_REGEX.matchEntire(trimmed)
            ?: throw ValidationException(field, "$field must match YYYY-MM-DD.")
        val year = match.groupValues[1].toInt()
        val month = match.groupValues[2].toInt()
        val day = match.groupValues[3].toInt()
        if (!ApiKeyRedactor.isValidCalendarDateTime(year, month, day, 0, 0, 0)) {
            throw ValidationException(field, "$field is not a valid calendar date: $trimmed")
        }
        return trimmed
    }

    /**
     * Validates `created` filter as either strict calendar `"YYYY-MM-DD HH:MM:SS"`
     * (rejecting month 13, Feb 30, non-leap Feb 29, hour 24, minute/second 60)
     * or a non-negative ASCII integer string representing minutes ago.
     */
    fun validateCreatedFilter(value: String?, field: String = "created"): String? {
        if (value == null) return null
        val trimmed = requireNonEmpty(value, field)
        if (ASCII_DIGITS_REGEX.matches(trimmed)) {
            return trimmed
        }
        val match = DATE_TIME_REGEX.matchEntire(trimmed)
            ?: throw ValidationException(
                field,
                "$field must be a non-negative integer (minutes ago) or strict YYYY-MM-DD HH:MM:SS timestamp.",
            )
        val year = match.groupValues[1].toInt()
        val month = match.groupValues[2].toInt()
        val day = match.groupValues[3].toInt()
        val hour = match.groupValues[4].toInt()
        val minute = match.groupValues[5].toInt()
        val second = match.groupValues[6].toInt()
        if (!ApiKeyRedactor.isValidCalendarDateTime(year, month, day, hour, minute, second)) {
            throw ValidationException(field, "$field is not a valid calendar date/time: $trimmed")
        }
        return trimmed
    }

    fun encodePathSegment(segment: String): String =
        DoodStreamException.percentEncodeComponent(segment)

    fun encodeQueryValue(value: String): String =
        DoodStreamException.percentEncodeComponent(value)
}
