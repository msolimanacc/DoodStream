package io.github.msolimanacc.doodstream.domain;

import java.net.URI;
import java.net.http.HttpClient;
import java.time.Duration;
import java.util.Objects;

/**
 * Immutable client configuration for {@link io.github.msolimanacc.doodstream.DoodStreamClient}.
 * {@link #toString()} always redacts the API key.
 */
public final class DoodStreamConfig {

    public static final String DEFAULT_BASE_URL = "https://doodapi.co/api";
    public static final String DEFAULT_EMBED_BASE_URL = "https://dood.so";
    public static final Duration DEFAULT_REQUEST_TIMEOUT = Duration.ofSeconds(30);
    public static final Duration DEFAULT_UPLOAD_TIMEOUT = Duration.ofMinutes(10);
    public static final String DEFAULT_USER_AGENT = "doodstream-java/1.0.0";

    private final String apiKey;
    private final String baseUrl;
    private final String embedBaseUrl;
    private final Duration requestTimeout;
    private final Duration uploadTimeout;
    private final RetryPolicy retryPolicy;
    private final String userAgent;
    private final HttpClient httpClient;
    private final HttpTransport httpTransport;
    private final Sleeper sleeper;
    private final RateLimiter rateLimiter;

    private DoodStreamConfig(Builder builder) {
        if (builder.apiKey == null || builder.apiKey.isBlank()) {
            throw new ValidationException("apiKey", "apiKey is required and cannot be blank.");
        }
        this.apiKey = builder.apiKey.trim();
        this.baseUrl = normalizeBaseUrl(builder.baseUrl, "baseUrl");
        this.embedBaseUrl = normalizeBaseUrl(builder.embedBaseUrl, "embedBaseUrl");
        this.requestTimeout = Objects.requireNonNull(builder.requestTimeout, "requestTimeout must not be null");
        this.uploadTimeout = Objects.requireNonNull(builder.uploadTimeout, "uploadTimeout must not be null");
        if (this.requestTimeout.isNegative() || this.requestTimeout.isZero()) {
            throw new ValidationException("requestTimeout", "requestTimeout must be positive.");
        }
        if (this.uploadTimeout.isNegative() || this.uploadTimeout.isZero()) {
            throw new ValidationException("uploadTimeout", "uploadTimeout must be positive.");
        }
        this.retryPolicy = Objects.requireNonNull(builder.retryPolicy, "retryPolicy must not be null");
        this.userAgent = builder.userAgent == null ? DEFAULT_USER_AGENT : builder.userAgent;
        this.httpClient = builder.httpClient;
        this.httpTransport = builder.httpTransport;
        this.sleeper = builder.sleeper != null ? builder.sleeper : duration -> {
            if (duration != null && !duration.isNegative() && !duration.isZero()) {
                Thread.sleep(duration);
            }
        };
        this.rateLimiter = builder.rateLimiter;
    }

    public static Builder builder(String apiKey) {
        return new Builder(apiKey);
    }

    public String apiKey() {
        return apiKey;
    }

    public String baseUrl() {
        return baseUrl;
    }

    public String embedBaseUrl() {
        return embedBaseUrl;
    }

    public Duration requestTimeout() {
        return requestTimeout;
    }

    public Duration uploadTimeout() {
        return uploadTimeout;
    }

    public RetryPolicy retryPolicy() {
        return retryPolicy;
    }

    public String userAgent() {
        return userAgent;
    }

    public HttpClient httpClient() {
        return httpClient;
    }

    public HttpTransport httpTransport() {
        return httpTransport;
    }

    public Sleeper sleeper() {
        return sleeper;
    }

    public RateLimiter rateLimiter() {
        return rateLimiter;
    }

    @Override
    public String toString() {
        return "DoodStreamConfig{"
                + "apiKey='" + DoodStreamException.REDACTED_MARKER + '\''
                + ", baseUrl='" + baseUrl + '\''
                + ", embedBaseUrl='" + embedBaseUrl + '\''
                + ", requestTimeout=" + requestTimeout
                + ", uploadTimeout=" + uploadTimeout
                + ", retryPolicy=" + retryPolicy
                + ", userAgent='" + userAgent + '\''
                + ", rateLimiterEnabled=" + (rateLimiter != null)
                + '}';
    }

    private static String normalizeBaseUrl(String raw, String paramName) {
        if (raw == null || raw.isBlank()) {
            throw new ValidationException(paramName, paramName + " must not be blank.");
        }
        String trimmed = raw.trim();
        while (trimmed.endsWith("/")) {
            trimmed = trimmed.substring(0, trimmed.length() - 1);
        }
        final URI uri;
        try {
            uri = URI.create(trimmed);
        } catch (IllegalArgumentException e) {
            throw new ValidationException(paramName, paramName + " must be a valid HTTP or HTTPS URL.");
        }
        String scheme = uri.getScheme();
        if (scheme == null || (!scheme.equalsIgnoreCase("http") && !scheme.equalsIgnoreCase("https"))
                || uri.getHost() == null || uri.getHost().isBlank()) {
            throw new ValidationException(paramName, paramName + " must be an absolute HTTP or HTTPS URL.");
        }
        return trimmed;
    }

    public static final class Builder {
        private final String apiKey;
        private String baseUrl = DEFAULT_BASE_URL;
        private String embedBaseUrl = DEFAULT_EMBED_BASE_URL;
        private Duration requestTimeout = DEFAULT_REQUEST_TIMEOUT;
        private Duration uploadTimeout = DEFAULT_UPLOAD_TIMEOUT;
        private RetryPolicy retryPolicy = RetryPolicy.DEFAULT;
        private String userAgent = DEFAULT_USER_AGENT;
        private HttpClient httpClient;
        private HttpTransport httpTransport;
        private Sleeper sleeper;
        private RateLimiter rateLimiter;

        private Builder(String apiKey) {
            this.apiKey = apiKey;
        }

        public Builder baseUrl(String baseUrl) {
            this.baseUrl = baseUrl;
            return this;
        }

        public Builder embedBaseUrl(String embedBaseUrl) {
            this.embedBaseUrl = embedBaseUrl;
            return this;
        }

        public Builder requestTimeout(Duration requestTimeout) {
            this.requestTimeout = requestTimeout;
            return this;
        }

        public Builder uploadTimeout(Duration uploadTimeout) {
            this.uploadTimeout = uploadTimeout;
            return this;
        }

        public Builder retryPolicy(RetryPolicy retryPolicy) {
            this.retryPolicy = retryPolicy;
            return this;
        }

        public Builder userAgent(String userAgent) {
            this.userAgent = userAgent;
            return this;
        }

        public Builder httpClient(HttpClient httpClient) {
            this.httpClient = httpClient;
            return this;
        }

        public Builder httpTransport(HttpTransport httpTransport) {
            this.httpTransport = httpTransport;
            return this;
        }

        public Builder sleeper(Sleeper sleeper) {
            this.sleeper = sleeper;
            return this;
        }

        public Builder rateLimiter(RateLimiter rateLimiter) {
            this.rateLimiter = rateLimiter;
            return this;
        }

        public DoodStreamConfig build() {
            return new DoodStreamConfig(this);
        }
    }
}
