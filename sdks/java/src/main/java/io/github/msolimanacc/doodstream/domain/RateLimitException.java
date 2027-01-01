package io.github.msolimanacc.doodstream.domain;

import java.time.Duration;

/**
 * Thrown on HTTP/API 429 rate-limit responses.
 */
public class RateLimitException extends ApiException {

    private final Duration retryAfter;

    public RateLimitException(
            String message,
            int status,
            String apiMessage,
            String serverTime,
            String bodySnippet,
            Duration retryAfter,
            String apiKey
    ) {
        super(message, status, apiMessage, serverTime, bodySnippet, apiKey);
        this.retryAfter = retryAfter;
    }

    public Duration retryAfter() {
        return retryAfter;
    }
}
