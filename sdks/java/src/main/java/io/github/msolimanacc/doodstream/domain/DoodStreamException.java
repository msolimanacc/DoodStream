package io.github.msolimanacc.doodstream.domain;

import java.net.URLEncoder;
import java.nio.charset.StandardCharsets;
import java.util.regex.Pattern;

/**
 * Base exception for all DoodStream SDK errors. Always redacts API keys from messages.
 */
public class DoodStreamException extends RuntimeException {

    public static final String REDACTED_MARKER = "[REDACTED]";

    private static final Pattern JSON_KEY_PATTERN = Pattern.compile(
            "(?i)(\"(?:api_key|key)\"\\s*:\\s*\")((?:\\\\.|[^\"\\\\])*)(\")");
    private static final Pattern FORM_KEY_PATTERN = Pattern.compile(
            "(?i)((?:^|[\\s,;&?])(?:api_key|key)=)([^&\\s\"'#,;]*)");
    private static final Pattern BARE_KEY_PATTERN = Pattern.compile(
            "(\\?)([^=&\\s\"'#]+)([&\\s\"'#]|$)");

    public DoodStreamException(String message) {
        super(redactPatterns(message), null);
    }

    public DoodStreamException(String message, String apiKey) {
        super(redact(message, apiKey), null);
    }

    /**
     * Redacts known API key values (raw and URL-encoded) plus URL/form/JSON key patterns.
     */
    public static String redact(String input, String apiKey) {
        if (input == null || input.isEmpty()) {
            return "";
        }
        String out = input;
        if (apiKey != null && !apiKey.isEmpty()) {
            out = out.replace(apiKey, REDACTED_MARKER);
            String encoded = URLEncoder.encode(apiKey, StandardCharsets.UTF_8);
            if (!encoded.equals(apiKey)) {
                out = out.replace(encoded, REDACTED_MARKER);
            }
        }
        return redactPatterns(out);
    }

    /**
     * Redacts JSON {@code "api_key"}/{@code "key"} (preserving closing quote), query/form
     * {@code api_key=}/{@code key=}, and bare {@code ?{api_key}} (preserving {@code &} delimiter).
     */
    public static String redactPatterns(String input) {
        if (input == null || input.isEmpty()) {
            return "";
        }
        String out = JSON_KEY_PATTERN.matcher(input).replaceAll("$1" + REDACTED_MARKER + "$3");
        out = FORM_KEY_PATTERN.matcher(out).replaceAll("$1" + REDACTED_MARKER);
        out = BARE_KEY_PATTERN.matcher(out).replaceAll("$1" + REDACTED_MARKER + "$3");
        return out;
    }

    @Override
    public String toString() {
        String name = getClass().getName();
        String message = getLocalizedMessage();
        return message != null ? name + ": " + message : name;
    }
}
