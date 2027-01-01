package io.github.msolimanacc.doodstream.domain;

/**
 * Thrown for transport-level I/O, timeout, or interruption failures.
 * Never attaches raw underlying HTTP transport exceptions as {@code cause}.
 */
public class NetworkException extends DoodStreamException {

    private final boolean timeout;

    public NetworkException(String message, boolean timeout, String apiKey) {
        super(message, apiKey);
        this.timeout = timeout;
    }

    public boolean isTimeout() {
        return timeout;
    }
}
