package io.github.msolimanacc.doodstream.infrastructure;

import io.github.msolimanacc.doodstream.domain.*;

import java.io.FileNotFoundException;
import java.io.IOException;
import java.io.InputStream;
import java.net.URI;
import java.net.URLEncoder;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpTimeoutException;
import java.nio.charset.StandardCharsets;
import java.time.Duration;
import java.time.Instant;
import java.util.*;

/**
 * Default {@link HttpTransport} backed by {@link java.net.http.HttpClient}.
 * Streams multipart uploads via {@link HttpRequest.BodyPublishers#concat} with zero full-file RAM buffering,
 * and never attaches raw underlying HTTP exceptions as {@code cause}.
 */
public final class JdkHttpTransport implements HttpTransport {

    private final DoodStreamConfig config;
    private final HttpClient httpClient;
    private final HttpClient noRedirectHttpClient;
    private final boolean ownsClient;

    public JdkHttpTransport(DoodStreamConfig config) {
        this.config = config;
        if (config.httpClient() != null) {
            this.httpClient = config.httpClient();
            this.noRedirectHttpClient = config.httpClient();
            this.ownsClient = false;
        } else {
            this.httpClient = HttpClient.newBuilder()
                    .connectTimeout(config.requestTimeout())
                    .followRedirects(HttpClient.Redirect.NORMAL)
                    .build();
            this.noRedirectHttpClient = HttpClient.newBuilder()
                    .connectTimeout(config.requestTimeout())
                    .followRedirects(HttpClient.Redirect.NEVER)
                    .build();
            this.ownsClient = true;
        }
    }

    @Override
    public HttpResponse get(String path, Map<String, String> query, boolean idempotent) {
        URI uri = buildGetUri(path, query);
        HttpRequest.Builder reqBuilder = HttpRequest.newBuilder(uri)
                .timeout(config.requestTimeout())
                .header("Accept", "application/json")
                .GET();
        if (!config.userAgent().isBlank()) {
            reqBuilder.header("User-Agent", config.userAgent());
        }
        return send(httpClient, reqBuilder.build());
    }

    @Override
    public HttpResponse postMultipart(String absoluteUrl, Map<String, String> fields, MultipartFilePart filePart) {
        URI uri = appendBareApiKey(absoluteUrl);
        String boundary = "----DoodStreamBoundary" + UUID.randomUUID().toString().replace("-", "");

        byte[] prefix = buildMultipartPrefix(boundary, fields, filePart);
        byte[] suffix = ("\r\n--" + boundary + "--\r\n").getBytes(StandardCharsets.UTF_8);

        HttpRequest.BodyPublisher filePublisher = createStreamingFilePublisher(filePart);
        HttpRequest.BodyPublisher bodyPublisher = HttpRequest.BodyPublishers.concat(
                HttpRequest.BodyPublishers.ofByteArray(prefix),
                filePublisher,
                HttpRequest.BodyPublishers.ofByteArray(suffix)
        );

        HttpRequest.Builder reqBuilder = HttpRequest.newBuilder(uri)
                .timeout(config.uploadTimeout())
                .header("Accept", "application/json")
                .header("Content-Type", "multipart/form-data; boundary=" + boundary)
                .POST(bodyPublisher);
        if (!config.userAgent().isBlank()) {
            reqBuilder.header("User-Agent", config.userAgent());
        }
        HttpClient targetClient = filePart.replayable() ? httpClient : noRedirectHttpClient;
        return send(targetClient, reqBuilder.build());
    }

    @Override
    public void close() {
        if (ownsClient) {
            try {
                httpClient.close();
            } finally {
                noRedirectHttpClient.close();
            }
        }
    }

    private URI buildGetUri(String path, Map<String, String> query) {
        String normalizedPath = path.startsWith("/") ? path : "/" + path;
        StringBuilder sb = new StringBuilder(config.baseUrl()).append(normalizedPath);
        sb.append("?key=").append(encodeQueryValue(config.apiKey()));
        if (query != null && !query.isEmpty()) {
            List<String> keys = new ArrayList<>(query.keySet());
            Collections.sort(keys);
            for (String k : keys) {
                String v = query.get(k);
                if (v != null) {
                    sb.append('&').append(encodeQueryValue(k)).append('=').append(encodeQueryValue(v));
                }
            }
        }
        return URI.create(sb.toString());
    }

    private URI appendBareApiKey(String absoluteUrl) {
        if (absoluteUrl == null || absoluteUrl.isBlank()) {
            throw new ValidationException("uploadServerUrl", "uploadServerUrl is required and cannot be blank.");
        }
        final URI parsed;
        try {
            parsed = URI.create(absoluteUrl.trim());
        } catch (IllegalArgumentException e) {
            throw new ValidationException("uploadServerUrl", "uploadServerUrl must be a valid HTTP or HTTPS URL.");
        }
        String scheme = parsed.getScheme();
        if (scheme == null || (!scheme.equalsIgnoreCase("http") && !scheme.equalsIgnoreCase("https"))
                || parsed.getHost() == null || parsed.getHost().isBlank()) {
            throw new ValidationException("uploadServerUrl", "uploadServerUrl must be an absolute HTTP or HTTPS URL.");
        }
        String encodedKey = encodeQueryValue(config.apiKey());
        String existingQuery = parsed.getRawQuery();
        String newQuery = (existingQuery == null || existingQuery.isEmpty())
                ? encodedKey
                : existingQuery + "&" + encodedKey;
        String rebuilt = parsed.getScheme() + "://" + parsed.getRawAuthority()
                + (parsed.getRawPath() == null ? "" : parsed.getRawPath())
                + "?" + newQuery
                + (parsed.getRawFragment() == null ? "" : "#" + parsed.getRawFragment());
        return URI.create(rebuilt);
    }

    private byte[] buildMultipartPrefix(String boundary, Map<String, String> fields, MultipartFilePart filePart) {
        StringBuilder sb = new StringBuilder();
        if (fields != null && !fields.isEmpty()) {
            List<String> keys = new ArrayList<>(fields.keySet());
            Collections.sort(keys);
            for (String k : keys) {
                String v = fields.get(k);
                if (v != null) {
                    sb.append("--").append(boundary).append("\r\n")
                            .append("Content-Disposition: form-data; name=\"")
                            .append(ApiKeyRedactor.escapeMultipartFilename(k))
                            .append("\"\r\n\r\n")
                            .append(ApiKeyRedactor.stripCrLf(v))
                            .append("\r\n");
                }
            }
        }
        String safeContentType = ApiKeyRedactor.sanitizeHeaderValue(
                filePart.contentType(), MultipartFilePart.DEFAULT_CONTENT_TYPE);
        sb.append("--").append(boundary).append("\r\n")
                .append("Content-Disposition: form-data; name=\"")
                .append(ApiKeyRedactor.escapeMultipartFilename(filePart.fieldName()))
                .append("\"; filename=\"")
                .append(ApiKeyRedactor.escapeMultipartFilename(filePart.fileName()))
                .append("\"\r\n")
                .append("Content-Type: ").append(safeContentType).append("\r\n\r\n");
        return sb.toString().getBytes(StandardCharsets.UTF_8);
    }

    private HttpRequest.BodyPublisher createStreamingFilePublisher(MultipartFilePart filePart) {
        if (filePart.filePath() != null) {
            try {
                return HttpRequest.BodyPublishers.ofFile(filePart.filePath());
            } catch (FileNotFoundException e) {
                throw new NetworkException("Upload file not found: " + filePart.fileName(), false, config.apiKey());
            }
        }
        if (filePart.streamFactory() != null) {
            return HttpRequest.BodyPublishers.ofInputStream(() -> {
                InputStream supplied = filePart.streamFactory().get();
                if (supplied == null) {
                    throw new ValidationException("streamFactory", "streamFactory returned null InputStream.");
                }
                return supplied;
            });
        }
        return HttpRequest.BodyPublishers.ofInputStream(filePart::stream);
    }

    private HttpResponse send(HttpClient client, HttpRequest request) {
        try {
            java.net.http.HttpResponse<String> jdkResp = client.send(
                    request,
                    java.net.http.HttpResponse.BodyHandlers.ofString(StandardCharsets.UTF_8)
            );
            Map<String, String> flatHeaders = new LinkedHashMap<>();
            jdkResp.headers().map().forEach((name, values) -> {
                if (values != null && !values.isEmpty()) {
                    flatHeaders.put(name, values.get(0));
                }
            });
            String retryAfterHeader = jdkResp.headers().firstValue("Retry-After").orElse(null);
            Duration retryAfter = ApiKeyRedactor.parseRetryAfter(
                    retryAfterHeader,
                    Instant.now(),
                    ApiKeyRedactor.DEFAULT_MAX_RETRY_AFTER
            );
            return new HttpResponse(jdkResp.statusCode(), jdkResp.body(), retryAfter, flatHeaders);
        } catch (HttpTimeoutException e) {
            throw new NetworkException("HTTP request timed out: " + safeMessage(e), true, config.apiKey());
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
            throw new NetworkException("HTTP request was interrupted.", false, config.apiKey());
        } catch (IOException | IllegalArgumentException e) {
            throw new NetworkException("HTTP request failed: " + safeMessage(e), false, config.apiKey());
        }
    }

    private String safeMessage(Throwable t) {
        String raw = t.getMessage();
        if (raw == null || raw.isBlank()) {
            return t.getClass().getSimpleName();
        }
        return ApiKeyRedactor.redact(raw, config.apiKey());
    }

    private static String encodeQueryValue(String value) {
        return URLEncoder.encode(value, StandardCharsets.UTF_8);
    }
}
