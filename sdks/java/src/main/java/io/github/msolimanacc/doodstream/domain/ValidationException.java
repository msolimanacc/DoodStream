package io.github.msolimanacc.doodstream.domain;

/**
 * Thrown when caller-supplied parameters fail client-side validation.
 */
public class ValidationException extends DoodStreamException {

    private final String param;

    public ValidationException(String param, String message) {
        super(message);
        this.param = param;
    }

    public ValidationException(String message) {
        super(message);
        this.param = null;
    }

    public String param() {
        return param;
    }
}
