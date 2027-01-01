package io.github.msolimanacc.doodstream.application;

import io.github.msolimanacc.doodstream.domain.DoodStreamConfig;
import io.github.msolimanacc.doodstream.domain.EmbedUrlOptions;
import io.github.msolimanacc.doodstream.domain.SubtitleTrack;
import io.github.msolimanacc.doodstream.domain.ValidationException;

import java.net.URI;
import java.net.URLEncoder;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;

/**
 * Pure, zero-network URL builders for DoodStream embed extras (posters and remote subtitles).
 */
public final class ExtrasService {

    private final String embedBaseUrl;

    public ExtrasService() {
        this(DoodStreamConfig.DEFAULT_EMBED_BASE_URL);
    }

    public ExtrasService(String embedBaseUrl) {
        String valid = ValidationUtils.validateHttpUrl(embedBaseUrl, "embedBaseUrl");
        while (valid.endsWith("/")) {
            valid = valid.substring(0, valid.length() - 1);
        }
        this.embedBaseUrl = valid;
    }

    public String extractFileCode(String fileCodeOrEmbedPath) {
        String normalized = ValidationUtils.requireNonEmpty(fileCodeOrEmbedPath, "fileCodeOrEmbedPath");
        String lower = normalized.toLowerCase(Locale.ROOT);
        if (lower.startsWith("http://") || lower.startsWith("https://") || normalized.startsWith("//")) {
            String toParse = normalized.startsWith("//") ? "https:" + normalized : normalized;
            final URI uri;
            try {
                uri = URI.create(toParse);
            } catch (IllegalArgumentException e) {
                throw new ValidationException("fileCodeOrEmbedPath", "Invalid embed URL.");
            }
            if (uri.getHost() == null || uri.getHost().isBlank()) {
                throw new ValidationException("fileCodeOrEmbedPath", "Invalid embed URL.");
            }
            if (uri.getRawQuery() != null || uri.getRawFragment() != null) {
                throw new ValidationException("fileCodeOrEmbedPath",
                        "Embed URL must not include a query string or fragment.");
            }
            String path = uri.getRawPath();
            if (path == null || !path.startsWith("/e/")) {
                throw new ValidationException("fileCodeOrEmbedPath", "Embed URL path must start with /e/.");
            }
            normalized = path.substring(3);
        } else if (normalized.startsWith("/e/")) {
            normalized = normalized.substring(3);
        } else if (normalized.startsWith("/")) {
            throw new ValidationException("fileCodeOrEmbedPath", "Relative embed path must start with /e/.");
        }

        if (normalized.isEmpty()
                || normalized.indexOf('/') >= 0
                || normalized.indexOf('?') >= 0
                || normalized.indexOf('#') >= 0) {
            throw new ValidationException("fileCodeOrEmbedPath",
                    "Could not extract a valid file code without extra path segments.");
        }
        for (int i = 0; i < normalized.length(); i++) {
            if (Character.isWhitespace(normalized.charAt(i))) {
                throw new ValidationException("fileCodeOrEmbedPath", "File code must not contain whitespace.");
            }
        }
        return normalized;
    }

    public String buildRemoteSplashUrl(String fileCodeOrEmbedPath, String posterUrl) {
        String code = extractFileCode(fileCodeOrEmbedPath);
        String cleanPoster = ValidationUtils.validateHttpUrl(posterUrl, "posterUrl");
        return embedBaseUrl + "/e/" + encodePathSegment(code) + "?c_poster=" + encodeQueryValue(cleanPoster);
    }

    public String buildRemoteSubtitlesUrl(String fileCodeOrEmbedPath, List<SubtitleTrack> subtitles) {
        String code = extractFileCode(fileCodeOrEmbedPath);
        if (subtitles == null || subtitles.isEmpty()) {
            throw new ValidationException("subtitles", "At least one subtitle track is required.");
        }
        List<String> params = buildSubtitleParams(subtitles);
        return embedBaseUrl + "/e/" + encodePathSegment(code) + "?" + String.join("&", params);
    }

    public String buildRemoteSubtitleJsonUrl(String fileCodeOrEmbedPath, String subtitleJsonUrl) {
        String code = extractFileCode(fileCodeOrEmbedPath);
        String cleanJson = ValidationUtils.validateHttpUrl(subtitleJsonUrl, "subtitleJsonUrl");
        return embedBaseUrl + "/e/" + encodePathSegment(code) + "?subtitle_json=" + encodeQueryValue(cleanJson);
    }

    public String buildEmbedUrl(String fileCodeOrEmbedPath, EmbedUrlOptions options) {
        String code = extractFileCode(fileCodeOrEmbedPath);
        if (options == null) {
            throw new ValidationException("options", "options cannot be null.");
        }
        boolean hasSubs = options.subtitles() != null && !options.subtitles().isEmpty();
        boolean hasJson = options.subtitleJsonUrl() != null && !options.subtitleJsonUrl().isBlank();
        if (hasSubs && hasJson) {
            throw new ValidationException("options",
                    "subtitles and subtitleJsonUrl cannot both be specified at the same time.");
        }

        List<String> params = new ArrayList<>();
        if (options.posterUrl() != null && !options.posterUrl().isBlank()) {
            String cleanPoster = ValidationUtils.validateHttpUrl(options.posterUrl(), "posterUrl");
            params.add("c_poster=" + encodeQueryValue(cleanPoster));
        }
        if (hasSubs) {
            params.addAll(buildSubtitleParams(options.subtitles()));
        } else if (hasJson) {
            String cleanJson = ValidationUtils.validateHttpUrl(options.subtitleJsonUrl(), "subtitleJsonUrl");
            params.add("subtitle_json=" + encodeQueryValue(cleanJson));
        }

        String base = embedBaseUrl + "/e/" + encodePathSegment(code);
        return params.isEmpty() ? base : base + "?" + String.join("&", params);
    }

    private static List<String> buildSubtitleParams(List<SubtitleTrack> subtitles) {
        List<String> params = new ArrayList<>(subtitles.size() * 2);
        for (int i = 0; i < subtitles.size(); i++) {
            SubtitleTrack track = subtitles.get(i);
            if (track == null) {
                throw new ValidationException("subtitles[" + i + "]", "Subtitle track cannot be null.");
            }
            int idx = i + 1;
            String cleanUrl = ValidationUtils.validateHttpUrl(track.fileUrl(), "subtitles[" + i + "].fileUrl");
            String cleanLabel = ValidationUtils.requireNonEmpty(track.label(), "subtitles[" + i + "].label");
            params.add("c" + idx + "_file=" + encodeQueryValue(cleanUrl));
            params.add("c" + idx + "_label=" + encodeQueryValue(cleanLabel));
        }
        return params;
    }

    private static String encodePathSegment(String segment) {
        return URLEncoder.encode(segment, StandardCharsets.UTF_8)
                .replace("+", "%20")
                .replace("%7E", "~");
    }

    private static String encodeQueryValue(String value) {
        return URLEncoder.encode(value, StandardCharsets.UTF_8);
    }
}
