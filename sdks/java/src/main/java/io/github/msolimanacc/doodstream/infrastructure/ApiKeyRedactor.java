package io.github.msolimanacc.doodstream.infrastructure;

import io.github.msolimanacc.doodstream.domain.DoodStreamException;

import java.time.Duration;
import java.time.Instant;
import java.time.ZonedDateTime;
import java.time.format.DateTimeFormatter;
import java.time.format.DateTimeParseException;

/**
 * Redacts API keys, escapes multipart filenames, normalizes response snippets, and parses {@code Retry-After}.
 */
public final class ApiKeyRedactor {

    public static final String REDACTED_VALUE = DoodStreamException.REDACTED_MARKER;
    public static final int DEFAULT_SNIPPET_MAX_LEN = 300;
    public static final Duration DEFAULT_MAX_RETRY_AFTER = Duration.ofHours(1);

    private ApiKeyRedactor() {}

    public static String redact(String input, String apiKey) {
        return DoodStreamException.redact(input, apiKey);
    }

    /**
     * Redacts sensitive key material FIRST, normalizes whitespace, then truncates to {@code maxLen} code points.
     */
    public static String createSnippet(String body, String apiKey, int maxLen) {
        if (body == null || body.isBlank()) {
            return "";
        }
        int limit = maxLen > 0 ? maxLen : DEFAULT_SNIPPET_MAX_LEN;
        String redacted = redact(body, apiKey).trim().replaceAll("\\s+", " ");
        if (redacted.isEmpty()) {
            return "";
        }
        if (redacted.codePointCount(0, redacted.length()) <= limit) {
            return redacted;
        }
        int endIndex = redacted.offsetByCodePoints(0, limit);
        return redacted.substring(0, endIndex) + "...";
    }

    /**
     * Escapes backslash BEFORE double-quote and strips CR/LF for RFC 7578 Content-Disposition filenames.
     */
    public static String escapeMultipartFilename(String fileName) {
        if (fileName == null || fileName.isEmpty()) {
            return "upload.bin";
        }
        return fileName
                .replace("\r", "")
                .replace("\n", "")
                .replace("\\", "\\\\")
                .replace("\"", "\\\"");
    }

    /**
     * Strips CR, LF, and ASCII control characters from MIME header values such as {@code Content-Type}.
     */
    public static String sanitizeHeaderValue(String value, String fallback) {
        if (value == null || value.isEmpty()) {
            return fallback;
        }
        StringBuilder sb = new StringBuilder(value.length());
        for (int i = 0; i < value.length(); i++) {
            char c = value.charAt(i);
            if (c >= 0x20 && c != 0x7F) {
                sb.append(c);
            }
        }
        String cleaned = sb.toString().trim();
        return cleaned.isEmpty() ? fallback : cleaned;
    }

    /**
     * Strips CR and LF characters from multipart form field values.
     */
    public static String stripCrLf(String value) {
        if (value == null || value.isEmpty()) {
            return "";
        }
        return value.replace("\r", "").replace("\n", "");
    }

    /**
     * Parses HTTP {@code Retry-After} as delta-seconds or RFC 1123 HTTP-date.
     * Guards against {@code NaN}, {@code Infinity}, {@code -Infinity}, negative values, and overflow.
     */
    public static Duration parseRetryAfter(String headerValue, Instant now, Duration maxDelay) {
        if (headerValue == null || headerValue.isBlank()) {
            return null;
        }
        String trimmed = headerValue.trim();
        Duration cap = (maxDelay != null && !maxDelay.isNegative() && !maxDelay.isZero())
                ? maxDelay
                : DEFAULT_MAX_RETRY_AFTER;
        double maxSecs = cap.getSeconds() + (cap.getNano() / 1_000_000_000.0);

        // Try numeric delta-seconds first.
        try {
            double seconds = Double.parseDouble(trimmed);
            if (!Double.isFinite(seconds)) {
                return null;
            }
            if (seconds < 0.0) {
                return Duration.ZERO;
            }
            if (seconds >= maxSecs) {
                return cap;
            }
            long millis = Math.round(seconds * 1000.0);
            if (millis < 0L) {
                return Duration.ZERO;
            }
            Duration parsed = Duration.ofMillis(millis);
            return parsed.compareTo(cap) > 0 ? cap : parsed;
        } catch (NumberFormatException ignored) {
            // Fall through to HTTP-date parsing.
        }

        try {
            ZonedDateTime target = ZonedDateTime.parse(trimmed, DateTimeFormatter.RFC_1123_DATE_TIME);
            Instant reference = now != null ? now : Instant.now();
            Duration delta = Duration.between(reference, target.toInstant());
            if (delta.isNegative()) {
                return Duration.ZERO;
            }
            return delta.compareTo(cap) > 0 ? cap : delta;
        } catch (DateTimeParseException ignored) {
            return null;
        }
    }
}
