package io.github.msolimanacc.doodstream;

import io.github.msolimanacc.doodstream.domain.*;
import io.github.msolimanacc.doodstream.infrastructure.ApiKeyRedactor;
import org.junit.jupiter.api.Test;

import java.time.Duration;
import java.time.Instant;
import java.time.ZoneOffset;
import java.time.format.DateTimeFormatter;
import java.util.*;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.function.Consumer;

import static org.junit.jupiter.api.Assertions.*;

class RetryAndRedactionTest {

    private static final String API_KEY = "sk_live_super_secret_key_42";

    private static final class SequenceTransport implements HttpTransport {
        final Deque<HttpResponse> queue = new ArrayDeque<>();
        final AtomicInteger calls = new AtomicInteger();

        void respond(int status, String body, Duration retryAfter) {
            queue.addLast(new HttpResponse(status, body, retryAfter, Map.of()));
        }

        @Override
        public HttpResponse get(String path, Map<String, String> query, boolean idempotent) {
            calls.incrementAndGet();
            return queue.removeFirst();
        }

        @Override
        public HttpResponse postMultipart(String absoluteUrl, Map<String, String> fields, MultipartFilePart filePart) {
            calls.incrementAndGet();
            return queue.removeFirst();
        }
    }

    private static int runOperation(Consumer<DoodStreamClient> op, int failureStatus, String failureBody) {
        SequenceTransport transport = new SequenceTransport();
        transport.respond(failureStatus, failureBody, null);
        transport.respond(200, "{\"msg\":\"OK\",\"status\":200,\"result\":{\"email\":\"a@b.com\",\"balance\":\"0\",\"storage_used\":\"0\",\"storage_left\":1,\"premim_expire\":\"\",\"folders\":[],\"files\":[],\"fld_id\":\"1\",\"total_slots\":\"1\",\"used_slots\":\"0\"}}", null);
        // For endpoints expecting string/array/bool result we just care about call count on retry!
        List<Duration> sleeps = new ArrayList<>();
        try (DoodStreamClient client = new DoodStreamClient(DoodStreamConfig.builder(API_KEY)
                .httpTransport(transport)
                .retryPolicy(new RetryPolicy(2, Duration.ofMillis(10), Duration.ofSeconds(1), 0.0))
                .sleeper(sleeps::add)
                .build())) {
            try {
                op.accept(client);
            } catch (DoodStreamException ignored) {
                // Parse mismatch or terminal 503 is expected for some ops; we assert attempt count.
            }
        }
        return transport.calls.get();
    }

    @Test
    void retries503OnlyOnThe13IdempotentReadGetsAndNotOn7MutatingGets() {
        List<Consumer<DoodStreamClient>> readGets = List.of(
                c -> c.account().getInfo(),
                c -> c.account().getStats(),
                c -> c.account().getDmcaList(),
                c -> c.upload().getUploadServer(),
                c -> c.remoteUpload().list(),
                c -> c.remoteUpload().getStatus("abc"),
                c -> c.remoteUpload().getSlots(),
                c -> c.folders().list(),
                c -> c.files().list(),
                c -> c.files().checkStatus("abc"),
                c -> c.files().getInfo("abc"),
                c -> c.files().getImages("abc"),
                c -> c.files().search("abc")
        );
        assertEquals(13, readGets.size());
        for (int i = 0; i < readGets.size(); i++) {
            int attempts = runOperation(readGets.get(i), 503, "Service Unavailable");
            assertEquals(2, attempts, "Read GET #" + i + " should retry on 503");
        }

        List<Consumer<DoodStreamClient>> mutatingGets = List.of(
                c -> c.folders().create("NewFolder"),
                c -> c.folders().rename("1", "Renamed"),
                c -> c.files().rename("abc", "NewTitle"),
                c -> c.files().move("abc", "0"),
                c -> c.upload().cloneFile("abc"),
                c -> c.remoteUpload().add("https://example.com/video.mp4"),
                c -> c.remoteUpload().restartErrors()
        );
        assertEquals(7, mutatingGets.size());
        for (int i = 0; i < mutatingGets.size(); i++) {
            int attempts = runOperation(mutatingGets.get(i), 503, "Service Unavailable");
            assertEquals(1, attempts, "Mutating GET #" + i + " must NOT retry on 503");
        }
    }

    @Test
    void retries429OnAll20GetsIncludingApiLevelString429() {
        List<Consumer<DoodStreamClient>> all20Gets = List.of(
                c -> c.account().getInfo(),
                c -> c.account().getStats(),
                c -> c.account().getDmcaList(),
                c -> c.upload().getUploadServer(),
                c -> c.remoteUpload().list(),
                c -> c.remoteUpload().getStatus("abc"),
                c -> c.remoteUpload().getSlots(),
                c -> c.folders().list(),
                c -> c.files().list(),
                c -> c.files().checkStatus("abc"),
                c -> c.files().getInfo("abc"),
                c -> c.files().getImages("abc"),
                c -> c.files().search("abc"),
                c -> c.folders().create("NewFolder"),
                c -> c.folders().rename("1", "Renamed"),
                c -> c.files().rename("abc", "NewTitle"),
                c -> c.files().move("abc", "0"),
                c -> c.upload().cloneFile("abc"),
                c -> c.remoteUpload().add("https://example.com/video.mp4"),
                c -> c.remoteUpload().restartErrors()
        );
        assertEquals(20, all20Gets.size());
        for (int i = 0; i < all20Gets.size(); i++) {
            assertEquals(2, runOperation(all20Gets.get(i), 429, "{\"msg\":\"Too Many Requests\",\"status\":\"429\"}"),
                    "GET #" + i + " should retry on HTTP 429");
            assertEquals(2, runOperation(all20Gets.get(i), 200, "{\"msg\":\"Too Many Requests\",\"status\":\"429\"}"),
                    "GET #" + i + " should retry on API-level 429");
        }
    }

    @Test
    void retryAfterGuardsNaNInfNegativeOverflowAndParsesHttpDate() {
        Instant now = Instant.parse("2027-01-01T00:00:00Z");
        Duration max = Duration.ofHours(1);

        assertNull(ApiKeyRedactor.parseRetryAfter("NaN", now, max));
        assertNull(ApiKeyRedactor.parseRetryAfter("Infinity", now, max));
        assertNull(ApiKeyRedactor.parseRetryAfter("+Infinity", now, max));
        assertNull(ApiKeyRedactor.parseRetryAfter("-Infinity", now, max));
        assertNull(ApiKeyRedactor.parseRetryAfter("not-a-date", now, max));
        assertEquals(Duration.ZERO, ApiKeyRedactor.parseRetryAfter("-5", now, max));
        assertEquals(Duration.ofSeconds(12), ApiKeyRedactor.parseRetryAfter("12", now, max));
        assertEquals(max, ApiKeyRedactor.parseRetryAfter("99999999999999999999999", now, max));
        assertEquals(max, ApiKeyRedactor.parseRetryAfter("1e308", now, max));

        String futureDate = DateTimeFormatter.RFC_1123_DATE_TIME
                .format(now.plusSeconds(45).atZone(ZoneOffset.UTC));
        assertEquals(Duration.ofSeconds(45), ApiKeyRedactor.parseRetryAfter(futureDate, now, max));
    }

    @Test
    void retryAfterClampsToConfiguredPolicyMaxDelay() {
        SequenceTransport transport = new SequenceTransport();
        transport.respond(429, "{\"msg\":\"Too Many Requests\",\"status\":429}", Duration.ofHours(1));
        transport.respond(200, "{\"msg\":\"OK\",\"status\":200,\"result\":[]}", null);

        List<Duration> sleeps = new ArrayList<>();
        Duration cap = Duration.ofSeconds(2);
        try (DoodStreamClient client = new DoodStreamClient(DoodStreamConfig.builder(API_KEY)
                .httpTransport(transport)
                .retryPolicy(new RetryPolicy(1, Duration.ofMillis(50), cap, 0.0))
                .sleeper(sleeps::add)
                .build())) {
            assertTrue(client.account().getStats().isEmpty());
        }
        assertEquals(List.of(cap), sleeps, "Retry-After delay must be clamped to configured RetryPolicy.maxDelay()");

        SequenceTransport zeroTransport = new SequenceTransport();
        zeroTransport.respond(429, "{\"msg\":\"Too Many Requests\",\"status\":429}", Duration.ofSeconds(30));
        zeroTransport.respond(200, "{\"msg\":\"OK\",\"status\":200,\"result\":[]}", null);

        List<Duration> zeroSleeps = new ArrayList<>();
        try (DoodStreamClient client = new DoodStreamClient(DoodStreamConfig.builder(API_KEY)
                .httpTransport(zeroTransport)
                .retryPolicy(new RetryPolicy(1, Duration.ofMillis(50), Duration.ZERO, 0.0))
                .sleeper(zeroSleeps::add)
                .build())) {
            assertTrue(client.account().getStats().isEmpty());
        }
        assertEquals(List.of(Duration.ZERO), zeroSleeps, "Retry-After must clamp to Duration.ZERO when maxDelay is zero");
    }

    @Test
    void redactsApiKeyAcrossConfigExceptionsJsonBareUrlAndSnippetBeforeTruncation() {
        DoodStreamConfig cfg = DoodStreamConfig.builder(API_KEY).build();
        assertFalse(cfg.toString().contains(API_KEY));
        assertTrue(cfg.toString().contains("[REDACTED]"));

        String jsonInput = "{\"api_key\":\"other_secret\",\"key\":\"" + API_KEY + "\",\"ok\":true}";
        String redactedJson = ApiKeyRedactor.redact(jsonInput, API_KEY);
        assertEquals("{\"api_key\":\"[REDACTED]\",\"key\":\"[REDACTED]\",\"ok\":true}", redactedJson);

        String bareUrl = "https://cdn.example.com/upload/01?" + API_KEY + "&foo=bar";
        String redactedBare = ApiKeyRedactor.redact(bareUrl, API_KEY);
        assertEquals("https://cdn.example.com/upload/01?[REDACTED]&foo=bar", redactedBare);

        String queryUrl = "https://doodapi.co/api/account/info?key=" + API_KEY + "&x=1";
        assertEquals("https://doodapi.co/api/account/info?key=[REDACTED]&x=1", ApiKeyRedactor.redact(queryUrl, API_KEY));

        // Redact BEFORE truncating so a key straddling the cut boundary is never partially leaked.
        String prefix = "a".repeat(20);
        String body = prefix + API_KEY + "z".repeat(50);
        String snippet = ApiKeyRedactor.createSnippet(body, API_KEY, 25);
        assertFalse(snippet.contains(API_KEY.substring(0, 5)));
        assertTrue(snippet.contains("[RED"));

        // Verify NetworkException from JDK transport never leaks raw API key or raw underlying cause.
        try (DoodStreamClient client = new DoodStreamClient(DoodStreamConfig.builder(API_KEY)
                .baseUrl("http://127.0.0.1:1/api")
                .requestTimeout(Duration.ofSeconds(2))
                .retryPolicy(RetryPolicy.NO_RETRY)
                .build())) {
            NetworkException ex = assertThrows(NetworkException.class, () -> client.account().getInfo());
            assertFalse(ex.getMessage().contains(API_KEY));
            assertFalse(ex.toString().contains(API_KEY));
            assertNull(ex.getCause(), "Raw transport Throwable cause must never be attached");
        }
    }

    @Test
    void retriesNon2xxWithEnvelope429OnReadMutatingAndReplayableUpload() {
        String env429Int = "{\"msg\":\"Rate limited\",\"status\":429}";
        String env429Str = "{\"msg\":\"Rate limited\",\"status\":\"429\"}";

        assertEquals(2, runOperation(c -> c.account().getInfo(), 400, env429Str));
        assertEquals(2, runOperation(c -> c.folders().rename("1", "New"), 500, env429Int));

        SequenceTransport transport = new SequenceTransport();
        transport.respond(500, env429Int, null);
        transport.respond(200, "{\"msg\":\"OK\",\"status\":200,\"result\":[]}", null);
        try (DoodStreamClient client = new DoodStreamClient(DoodStreamConfig.builder(API_KEY)
                .httpTransport(transport)
                .retryPolicy(new RetryPolicy(1, Duration.ofMillis(1), Duration.ofMillis(10), 0.0))
                .sleeper(d -> {})
                .build())) {
            MultipartFilePart replayable = MultipartFilePart.fromStreamFactory(
                    () -> new java.io.ByteArrayInputStream(new byte[]{1, 2, 3}), "demo.mp4");
            assertTrue(client.upload().uploadLocalFile("https://cdn.example.com/upload/01", replayable, null).isEmpty());
        }
        assertEquals(2, transport.calls.get(), "Replayable POST upload must retry on HTTP 500 with envelope 429");
    }

    @Test
    void rateLimiterIsInvokedForCustomHttpTransportAndOnRetries() {
        SequenceTransport transport = new SequenceTransport();
        transport.respond(429, "{\"msg\":\"Too Many Requests\",\"status\":429}", null);
        transport.respond(200, "{\"msg\":\"OK\",\"status\":200,\"result\":[]}", null);

        AtomicInteger permits = new AtomicInteger();
        try (DoodStreamClient client = new DoodStreamClient(DoodStreamConfig.builder(API_KEY)
                .httpTransport(transport)
                .retryPolicy(new RetryPolicy(1, Duration.ofMillis(1), Duration.ofMillis(10), 0.0))
                .sleeper(d -> {})
                .rateLimiter(permits::incrementAndGet)
                .build())) {
            assertTrue(client.account().getStats().isEmpty());
        }
        assertEquals(2, transport.calls.get());
        assertEquals(2, permits.get(), "RateLimiter must run once per attempt including retries on custom HttpTransport");

        // fixedRate first call should not wait spuriously regardless of System.nanoTime() sign.
        RateLimiter limiter = RateLimiter.fixedRate(1000.0);
        long start = System.nanoTime();
        limiter.acquire();
        assertTrue(Duration.ofNanos(System.nanoTime() - start).toMillis() < 200);
    }
}
