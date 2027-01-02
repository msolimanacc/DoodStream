package io.github.msolimanacc.doodstream.domain

import kotlin.time.Duration

/**
 * Base exception for all DoodStream SDK errors. Always redacts API keys from messages
 * and never attaches raw underlying transport exceptions as [cause].
 */
open class DoodStreamException(
    message: String,
    apiKey: String? = null,
) : RuntimeException(redact(message, apiKey), null) {

    override fun toString(): String {
        val name = this::class.simpleName ?: "DoodStreamException"
        val msg = message
        return if (msg != null) "$name: $msg" else name
    }

    companion object {
        const val REDACTED_MARKER = "[REDACTED]"

        private val JSON_KEY_REGEX = Regex(
            pattern = """("(?:api_key|key)"\s*:\s*")((?:\\.|[^"\\])*)(")""",
            option = RegexOption.IGNORE_CASE,
        )
        private val FORM_KEY_REGEX = Regex(
            pattern = """((?:^|[\s,;&?])(?:api_key|key)=)([^&\s"'#,;]*)""",
            option = RegexOption.IGNORE_CASE,
        )
        private val BARE_KEY_REGEX = Regex(
            pattern = """(\?)([^=&\s"'#]+)([&\s"'#]|$)""",
        )

        /**
         * Redacts exact API key occurrences (raw and percent-encoded) plus known JSON/query/bare-URL patterns.
         */
        fun redact(input: String?, apiKey: String? = null): String {
            if (input.isNullOrEmpty()) return ""
            var out = input
            if (!apiKey.isNullOrEmpty()) {
                out = out.replace(apiKey, REDACTED_MARKER)
                val encoded = percentEncodeComponent(apiKey)
                if (encoded != apiKey) {
                    out = out.replace(encoded, REDACTED_MARKER)
                }
            }
            return redactPatterns(out)
        }

        /**
         * Redacts JSON `"api_key"`/`"key"` (preserving closing quote), query/form `api_key=`/`key=`,
         * and bare `?{api_key}` (preserving `&` delimiter and leaving `?page=1` / `?key=[REDACTED]` intact).
         */
        fun redactPatterns(input: String?): String {
            if (input.isNullOrEmpty()) return ""
            var out = JSON_KEY_REGEX.replace(input) { match ->
                "${match.groupValues[1]}$REDACTED_MARKER${match.groupValues[3]}"
            }
            out = FORM_KEY_REGEX.replace(out) { match ->
                "${match.groupValues[1]}$REDACTED_MARKER"
            }
            out = BARE_KEY_REGEX.replace(out) { match ->
                "${match.groupValues[1]}$REDACTED_MARKER${match.groupValues[3]}"
            }
            return out
        }

        internal fun percentEncodeComponent(value: String): String {
            val bytes = value.encodeToByteArray()
            val sb = StringBuilder(bytes.size)
            for (b in bytes) {
                val unsigned = b.toInt() and 0xFF
                if (isUnreserved(unsigned)) {
                    sb.append(unsigned.toChar())
                } else {
                    sb.append('%')
                    sb.append(HEX_CHARS[unsigned ushr 4])
                    sb.append(HEX_CHARS[unsigned and 0x0F])
                }
            }
            return sb.toString()
        }

        private fun isUnreserved(c: Int): Boolean =
            (c in 'A'.code..'Z'.code) ||
                (c in 'a'.code..'z'.code) ||
                (c in '0'.code..'9'.code) ||
                c == '-'.code || c == '.'.code || c == '_'.code || c == '~'.code

        private const val HEX_CHARS = "0123456789ABCDEF"
    }
}

/**
 * HTTP or API-level error returned by DoodStream.
 */
open class ApiException(
    message: String,
    val statusCode: Int,
    val apiMessage: String = "",
    val serverTime: String? = null,
    val responseSnippet: String = "",
    apiKey: String? = null,
) : DoodStreamException(message, apiKey)

/**
 * Raised when API credentials are missing, invalid, or rejected (`401`/`403` or canonical 2xx auth phrases).
 */
class AuthenticationException(
    message: String,
    statusCode: Int = 403,
    apiMessage: String = "",
    serverTime: String? = null,
    responseSnippet: String = "",
    apiKey: String? = null,
) : ApiException(message, statusCode, apiMessage, serverTime, responseSnippet, apiKey)

/**
 * Raised when a requested resource is not found (`404`).
 */
class NotFoundException(
    message: String,
    statusCode: Int = 404,
    apiMessage: String = "",
    serverTime: String? = null,
    responseSnippet: String = "",
    apiKey: String? = null,
) : ApiException(message, statusCode, apiMessage, serverTime, responseSnippet, apiKey)

/**
 * Raised when rate limiting (`429` HTTP or API-level envelope) persists after retries.
 */
class RateLimitException(
    message: String,
    statusCode: Int = 429,
    apiMessage: String = "",
    serverTime: String? = null,
    responseSnippet: String = "",
    val retryAfter: Duration? = null,
    apiKey: String? = null,
) : ApiException(message, statusCode, apiMessage, serverTime, responseSnippet, apiKey)

/**
 * Raised on transport/network/timeout failures (with zero raw underlying exception attached).
 */
class NetworkException(
    message: String,
    val isTimeout: Boolean = false,
    apiKey: String? = null,
) : DoodStreamException(message, apiKey)

/**
 * Raised on invalid SDK configuration or request parameters before issuing any HTTP request.
 */
class ValidationException(
    val field: String,
    message: String,
    apiKey: String? = null,
) : DoodStreamException(message, apiKey)
