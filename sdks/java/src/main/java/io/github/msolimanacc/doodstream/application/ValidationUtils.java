package io.github.msolimanacc.doodstream.application;

import io.github.msolimanacc.doodstream.domain.ValidationException;

import java.net.URI;
import java.time.LocalDate;
import java.time.LocalDateTime;
import java.time.format.DateTimeFormatter;
import java.time.format.DateTimeParseException;
import java.time.format.ResolverStyle;
import java.util.ArrayList;
import java.util.List;
import java.util.regex.Pattern;

final class ValidationUtils {

    private static final Pattern ISO_DATE_PATTERN = Pattern.compile("^\\d{4}-\\d{2}-\\d{2}$");
    private static final Pattern TIMESTAMP_PATTERN = Pattern.compile("^\\d{4}-\\d{2}-\\d{2} \\d{2}:\\d{2}:\\d{2}$");
    private static final Pattern NON_NEGATIVE_INT_PATTERN = Pattern.compile("^\\d+$");

    private static final DateTimeFormatter STRICT_DATE = DateTimeFormatter
            .ofPattern("uuuu-MM-dd")
            .withResolverStyle(ResolverStyle.STRICT);
    private static final DateTimeFormatter STRICT_TIMESTAMP = DateTimeFormatter
            .ofPattern("uuuu-MM-dd HH:mm:ss")
            .withResolverStyle(ResolverStyle.STRICT);

    private ValidationUtils() {}

    static String requireNonEmpty(String value, String paramName) {
        if (value == null || value.isBlank()) {
            throw new ValidationException(paramName, paramName + " must not be empty.");
        }
        return value.trim();
    }

    static void requirePositive(int value, String paramName) {
        if (value <= 0) {
            throw new ValidationException(paramName, paramName + " must be greater than 0.");
        }
    }

    static void requireRange(int value, int min, int max, String paramName) {
        if (value < min || value > max) {
            throw new ValidationException(paramName, paramName + " must be between " + min + " and " + max + ".");
        }
    }

    static String validateIsoDate(String value, String paramName) {
        String trimmed = requireNonEmpty(value, paramName);
        if (!ISO_DATE_PATTERN.matcher(trimmed).matches()) {
            throw new ValidationException(paramName, paramName + " must be in YYYY-MM-DD format.");
        }
        try {
            LocalDate.parse(trimmed, STRICT_DATE);
        } catch (DateTimeParseException e) {
            throw new ValidationException(paramName, paramName + " must be a valid calendar date (YYYY-MM-DD).");
        }
        return trimmed;
    }

    /**
     * Validates {@code created} filter: either a valid calendar timestamp {@code "YYYY-MM-DD HH:MM:SS"}
     * or a non-negative integer number of minutes ago.
     */
    static String validateCreatedFilter(String value) {
        String trimmed = requireNonEmpty(value, "created");
        if (NON_NEGATIVE_INT_PATTERN.matcher(trimmed).matches()) {
            return trimmed;
        }
        if (!TIMESTAMP_PATTERN.matcher(trimmed).matches()) {
            throw new ValidationException("created",
                    "created must be a valid 'YYYY-MM-DD HH:MM:SS' timestamp or non-negative integer minutes ago.");
        }
        try {
            LocalDateTime.parse(trimmed, STRICT_TIMESTAMP);
        } catch (DateTimeParseException e) {
            throw new ValidationException("created",
                    "created must be a valid calendar date and time (YYYY-MM-DD HH:MM:SS).");
        }
        return trimmed;
    }

    static String validateHttpUrl(String value, String paramName) {
        String trimmed = requireNonEmpty(value, paramName);
        final URI uri;
        try {
            uri = URI.create(trimmed);
        } catch (IllegalArgumentException e) {
            throw new ValidationException(paramName, paramName + " must be a valid absolute HTTP or HTTPS URL.");
        }
        String scheme = uri.getScheme();
        if (scheme == null || (!scheme.equalsIgnoreCase("http") && !scheme.equalsIgnoreCase("https"))
                || uri.getHost() == null || uri.getHost().isBlank()) {
            throw new ValidationException(paramName, paramName + " must be a valid absolute HTTP or HTTPS URL.");
        }
        return trimmed;
    }

    static String validateFileCodes(List<String> codes) {
        if (codes == null || codes.isEmpty()) {
            throw new ValidationException("fileCodes", "At least one file code is required.");
        }
        List<String> cleaned = new ArrayList<>(codes.size());
        for (String code : codes) {
            cleaned.add(requireNonEmpty(code, "fileCodes"));
        }
        return String.join(",", cleaned);
    }
}
