package io.github.msolimanacc.doodstream.domain;

/**
 * Thrown on HTTP/API 401 or 403, or authentication-failure messages.
 */
public class AuthenticationException extends ApiException {

    public AuthenticationException(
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
