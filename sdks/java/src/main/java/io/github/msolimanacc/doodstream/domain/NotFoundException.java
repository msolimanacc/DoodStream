package io.github.msolimanacc.doodstream.domain;

/**
 * Thrown on HTTP/API 404 responses.
 */
public class NotFoundException extends ApiException {

    public NotFoundException(
            String message,
            int status,
            String apiMessage,
            String serverTime,
            String bodySnippet,
            String apiKey
    ) {
        super(message, status, apiMessage, serverTime, bodySnippet, apiKey);
    }
}
