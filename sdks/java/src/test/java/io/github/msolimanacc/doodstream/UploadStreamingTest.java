package io.github.msolimanacc.doodstream;

import com.sun.net.httpserver.HttpServer;
import io.github.msolimanacc.doodstream.domain.*;
import io.github.msolimanacc.doodstream.infrastructure.ApiKeyRedactor;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;

import java.io.ByteArrayInputStream;
import java.io.IOException;
import java.io.InputStream;
import java.net.InetSocketAddress;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.Duration;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicReference;

import static org.junit.jupiter.api.Assertions.*;

class UploadStreamingTest {

    private static final String API_KEY = "sk_upload_secret_123";
    private HttpServer server;
    private String baseUrl;
    private String uploadUrl;

    private final AtomicInteger uploadServerHits = new AtomicInteger();
    private final AtomicInteger uploadPostHits = new AtomicInteger();
    private final AtomicReference<String> lastQuery = new AtomicReference<>();
    private final AtomicReference<String> lastBody = new AtomicReference<>();
    private final AtomicReference<String> lastContentType = new AtomicReference<>();
    private int[] uploadStatuses = new int[]{200};

    private static final String UPLOAD_OK = """
            {"msg":"OK","server_time":"2017-08-11 04:30:07","status":200,"result":[{
              "download_url":"https://dood.to/d/xxx","single_img":"https://img.doodcdn.io/snaps/xxx.jpg",
              "status":200,"filecode":"xxx","splash_img":"https://img.doodcdn.io/splash/xxx.jpg",
              "canplay":1,"size":"12","length":"10","uploaded":"2017-08-11 04:30:07",
              "protected_embed":"https://dood.to/e/yyy","protected_dl":"https://dood.to/d/zzz","title":"demo"
            }]}
            """;

    @BeforeEach
    void startServer() throws IOException {
        uploadServerHits.set(0);
        uploadPostHits.set(0);
        lastQuery.set(null);
        lastBody.set(null);
        lastContentType.set(null);

        server = HttpServer.create(new InetSocketAddress("127.0.0.1", 0), 0);
        int port = server.getAddress().getPort();
        baseUrl = "http://127.0.0.1:" + port + "/api";
        uploadUrl = "http://127.0.0.1:" + port + "/upload/01";

        server.createContext("/api/upload/server", exchange -> {
            uploadServerHits.incrementAndGet();
            byte[] resp = ("{\"msg\":\"OK\",\"status\":200,\"result\":\"" + uploadUrl + "\"}")
                    .getBytes(StandardCharsets.UTF_8);
            exchange.getResponseHeaders().set("Content-Type", "application/json");
            exchange.sendResponseHeaders(200, resp.length);
            exchange.getResponseBody().write(resp);
            exchange.close();
        });

        server.createContext("/upload/01", exchange -> {
            int idx = uploadPostHits.getAndIncrement();
            lastQuery.set(exchange.getRequestURI().getRawQuery());
            lastContentType.set(exchange.getRequestHeaders().getFirst("Content-Type"));
            try (InputStream in = exchange.getRequestBody()) {
                lastBody.set(new String(in.readAllBytes(), StandardCharsets.UTF_8));
            }
            int status = idx < uploadStatuses.length ? uploadStatuses[idx] : 200;
            String payload = status == 429
                    ? "{\"msg\":\"Too Many Requests\",\"status\":429}"
                    : status == 503
                    ? "Service Unavailable"
                    : UPLOAD_OK;
            byte[] resp = payload.getBytes(StandardCharsets.UTF_8);
            exchange.getResponseHeaders().set("Content-Type", "application/json");
            exchange.sendResponseHeaders(status, resp.length);
            exchange.getResponseBody().write(resp);
            exchange.close();
        });
        server.start();
    }

    @AfterEach
    void stopServer() {
        if (server != null) {
            server.stop(0);
        }
    }

    private DoodStreamClient client(List<Duration> sleeps) {
        return new DoodStreamClient(DoodStreamConfig.builder(API_KEY)
                .baseUrl(baseUrl)
                .retryPolicy(new RetryPolicy(2, Duration.ofMillis(5), Duration.ofMillis(50), 0.0))
                .sleeper(sleeps::add)
                .build());
    }

    @Test
    void escapeMultipartFilenameEscapesBackslashBeforeQuoteAndStripsCrLf() {
        assertEquals("a\\\\b\\\"cd.mp4", ApiKeyRedactor.escapeMultipartFilename("a\\b\"c\r\nd.mp4"));
    }

    @Test
    void nonReplayableInputStreamDoesNotRetryOn429() {
        uploadStatuses = new int[]{429, 200};
        List<Duration> sleeps = new ArrayList<>();
        try (DoodStreamClient c = client(sleeps)) {
            InputStream stream = new ByteArrayInputStream("stream-bytes".getBytes(StandardCharsets.UTF_8));
            assertThrows(RateLimitException.class,
                    () -> c.upload().uploadFile(stream, "clip.mp4", "7"));
        }
        assertEquals(1, uploadServerHits.get());
        assertEquals(1, uploadPostHits.get(), "Non-replayable InputStream must NOT retry on 429");
        assertTrue(sleeps.isEmpty());
        assertEquals(API_KEY, lastQuery.get(), "Upload POST must use bare ?{api_key} without key=");
        assertTrue(lastBody.get().contains("name=\"api_key\""));
        assertTrue(lastBody.get().contains("name=\"fld_id\""));
        assertTrue(lastBody.get().contains("stream-bytes"));
    }

    @Test
    void replayableStreamFactoryRetriesOn429ReusingSameUploadServerUrlAndEscapesFilename() {
        uploadStatuses = new int[]{429, 200};
        AtomicInteger factoryOpens = new AtomicInteger();
        List<Duration> sleeps = new ArrayList<>();
        try (DoodStreamClient c = client(sleeps)) {
            List<UploadedFile> result = c.upload().uploadFile(() -> {
                factoryOpens.incrementAndGet();
                return new ByteArrayInputStream("factory-payload".getBytes(StandardCharsets.UTF_8));
            }, "dir\\my\"video\r\n.mp4", "99");
            assertEquals(1, result.size());
            assertEquals("xxx", result.get(0).fileCode());
        }
        assertEquals(1, uploadServerHits.get(), "Retry must reuse the exact same uploadServerUrl");
        assertEquals(2, uploadPostHits.get());
        assertEquals(2, factoryOpens.get());
        assertEquals(1, sleeps.size());
        assertTrue(lastBody.get().contains("filename=\"dir\\\\my\\\"video.mp4\""));
        assertTrue(lastBody.get().contains("factory-payload"));
    }

    @Test
    void replayablePathRetriesOn429ButNeverOn503(@TempDir Path tempDir) throws IOException {
        Path video = tempDir.resolve("sample.mp4");
        Files.writeString(video, "disk-video-content", StandardCharsets.UTF_8);

        uploadStatuses = new int[]{429, 200};
        List<Duration> sleeps = new ArrayList<>();
        try (DoodStreamClient c = client(sleeps)) {
            List<UploadedFile> uploaded = c.upload().uploadFile(video, null);
            assertEquals("xxx", uploaded.get(0).fileCode());
        }
        assertEquals(1, uploadServerHits.get());
        assertEquals(2, uploadPostHits.get());
        assertTrue(lastBody.get().contains("disk-video-content"));

        uploadServerHits.set(0);
        uploadPostHits.set(0);
        uploadStatuses = new int[]{503, 200};
        try (DoodStreamClient c = client(new ArrayList<>())) {
            assertThrows(ApiException.class, () -> c.upload().uploadFile(video, null));
        }
        assertEquals(1, uploadPostHits.get(), "Upload POST must NEVER retry on 503");
    }

    @Test
    void sanitizesCrLfInMultipartContentTypeAndFieldValues() {
        uploadStatuses = new int[]{200};
        try (DoodStreamClient c = client(new ArrayList<>())) {
            MultipartFilePart part = MultipartFilePart.fromStream(
                    new ByteArrayInputStream("body".getBytes(StandardCharsets.UTF_8)),
                    "clip.mp4",
                    "video/mp4\r\nX-Injected: evil");
            List<UploadedFile> uploaded = c.upload().uploadLocalFile(uploadUrl, part, "42\r\nX-Bad: 1");
            assertEquals(1, uploaded.size());
        }
        String sentBody = lastBody.get();
        assertFalse(sentBody.contains("\r\nX-Injected:"), "CR/LF must be stripped from multipart Content-Type");
        assertTrue(sentBody.contains("Content-Type: video/mp4X-Injected: evil"));
        assertFalse(sentBody.contains("\r\nX-Bad:"), "CR/LF must be stripped from multipart field values");
        assertTrue(sentBody.contains("42X-Bad: 1"));
    }

    @Test
    void nonReplayableUploadDoesNotFollow307Redirect() {
        AtomicInteger redirectTargetHits = new AtomicInteger();
        String redirectTargetUrl = uploadUrl.replace("/upload/01", "/upload/02");

        server.createContext("/upload/02", exchange -> {
            redirectTargetHits.incrementAndGet();
            byte[] resp = UPLOAD_OK.getBytes(StandardCharsets.UTF_8);
            exchange.sendResponseHeaders(200, resp.length);
            exchange.getResponseBody().write(resp);
            exchange.close();
        });
        server.createContext("/upload/redirect", exchange -> {
            uploadPostHits.incrementAndGet();
            try (InputStream in = exchange.getRequestBody()) {
                in.readAllBytes();
            }
            byte[] resp = "{\"msg\":\"Redirect\",\"status\":307}".getBytes(StandardCharsets.UTF_8);
            exchange.getResponseHeaders().set("Location", redirectTargetUrl);
            exchange.getResponseHeaders().set("Content-Type", "application/json");
            exchange.sendResponseHeaders(307, resp.length);
            exchange.getResponseBody().write(resp);
            exchange.close();
        });

        String redirectUrl = uploadUrl.replace("/upload/01", "/upload/redirect");
        try (DoodStreamClient c = client(new ArrayList<>())) {
            MultipartFilePart nonReplayable = MultipartFilePart.fromStream(
                    new ByteArrayInputStream("once-only".getBytes(StandardCharsets.UTF_8)),
                    "clip.mp4",
                    "video/mp4");
            ApiException ex = assertThrows(ApiException.class,
                    () -> c.upload().uploadLocalFile(redirectUrl, nonReplayable, null));
            assertEquals(307, ex.status());
        }
        assertEquals(1, uploadPostHits.get());
        assertEquals(0, redirectTargetHits.get(), "Non-replayable InputStream upload must NOT follow 307 redirects");
    }
}
