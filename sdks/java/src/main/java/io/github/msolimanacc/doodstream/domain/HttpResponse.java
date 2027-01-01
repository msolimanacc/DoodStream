package io.github.msolimanacc.doodstream.domain;

import java.time.Duration;
import java.util.Map;

/**
 * Normalized HTTP response returned by an {@link HttpTransport}.
 */
public record HttpResponse(int statusCode, String body, Duration retryAfter, Map<String, String> headers) {

    public HttpResponse {
        body = body == null ? "" : body;
        headers = headers == null ? Map.of() : Map.copyOf(headers);
    }

    public HttpResponse(int statusCode, String body) {
        this(statusCode, body, null, Map.of());
    }

    public HttpResponse(int statusCode, String body, Duration retryAfter) {
        this(statusCode, body, retryAfter, Map.of());
    }
}
