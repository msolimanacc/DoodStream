package io.github.msolimanacc.doodstream.domain;

/**
 * Thrown when DoodStream returns an error status, invalid envelope, or unexpected payload shape.
 */
public class ApiException extends DoodStreamException {

    private final int status;
    private final String apiMessage;
    private final String serverTime;
    private final String bodySnippet;

    public ApiException(
            String message,
            int status,
            String apiMessage,
            String serverTime,
            String bodySnippet,
            String apiKey
    ) {
        super(message, apiKey);
        this.status = status;
        this.apiMessage = apiMessage != null ? redact(apiMessage, apiKey) : "";
        this.serverTime = serverTime != null ? serverTime : "";
        this.bodySnippet = bodySnippet != null ? redact(bodySnippet, apiKey) : "";
    }

    public int status() {
        return status;
    }

    public String apiMessage() {
        return apiMessage;
    }

    public String serverTime() {
        return serverTime;
    }

    public String bodySnippet() {
        return bodySnippet;
    }
}
