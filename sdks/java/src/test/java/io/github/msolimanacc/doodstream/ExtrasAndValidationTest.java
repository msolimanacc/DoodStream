package io.github.msolimanacc.doodstream;

import io.github.msolimanacc.doodstream.application.ExtrasService;
import io.github.msolimanacc.doodstream.domain.*;
import org.junit.jupiter.api.Test;

import java.util.List;
import java.util.Map;

import static org.junit.jupiter.api.Assertions.*;

class ExtrasAndValidationTest {

    private static DoodStreamClient failingNetworkClient() {
        return new DoodStreamClient(DoodStreamConfig.builder("sk_test_val")
                .embedBaseUrl("https://embed.example.com/")
                .httpTransport(new HttpTransport() {
                    @Override
                    public HttpResponse get(String path, Map<String, String> query, boolean idempotent) {
                        throw new AssertionError("No network call expected");
                    }

                    @Override
                    public HttpResponse postMultipart(String absoluteUrl, Map<String, String> fields, MultipartFilePart filePart) {
                        throw new AssertionError("No network call expected");
                    }
                })
                .build());
    }

    @Test
    void extrasBuildersRewriteMirrorsPathEscapeAndRequireZeroNetwork() {
        try (DoodStreamClient client = failingNetworkClient()) {
            ExtrasService extras = client.extras();

            assertEquals("https://embed.example.com/e/abc123?c_poster=https%3A%2F%2Fcdn.example.com%2Fp.jpg",
                    extras.buildRemoteSplashUrl("https://dood.re/e/abc123", "https://cdn.example.com/p.jpg"));

            assertEquals("https://embed.example.com/e/abc123?c1_file=https%3A%2F%2Fcdn.example.com%2Fen.vtt&c1_label=English&c2_file=https%3A%2F%2Fcdn.example.com%2Far.vtt&c2_label=Arabic+Sub",
                    extras.buildRemoteSubtitlesUrl("//dood.li/e/abc123", List.of(
                            new SubtitleTrack("https://cdn.example.com/en.vtt", "English"),
                            new SubtitleTrack("https://cdn.example.com/ar.vtt", "Arabic Sub"))));

            assertEquals("https://embed.example.com/e/abc123?subtitle_json=https%3A%2F%2Fcdn.example.com%2Fsubs.json",
                    extras.buildRemoteSubtitleJsonUrl("/e/abc123", "https://cdn.example.com/subs.json"));

            assertEquals("https://embed.example.com/e/code%2B1?c_poster=https%3A%2F%2Fcdn.example.com%2Fp.jpg&subtitle_json=https%3A%2F%2Fcdn.example.com%2Fs.json",
                    extras.buildEmbedUrl("code+1", new EmbedUrlOptions(
                            "https://cdn.example.com/p.jpg",
                            null,
                            "https://cdn.example.com/s.json")));

            assertEquals("https://embed.example.com/e/plain1",
                    extras.buildEmbedUrl("plain1", new EmbedUrlOptions(null, null, null)));
        }
    }

    @Test
    void extrasRejectsInvalidCodesNonEmbedUrlsAndMutuallyExclusiveSubtitles() {
        ExtrasService extras = new ExtrasService();
        assertThrows(ValidationException.class, () -> extras.buildRemoteSplashUrl("", "https://a.com/p.jpg"));
        assertThrows(ValidationException.class, () -> extras.buildRemoteSplashUrl("https://dood.re/d/abc123", "https://a.com/p.jpg"));
        assertThrows(ValidationException.class, () -> extras.buildRemoteSplashUrl("https://dood.re/e/abc/extra", "https://a.com/p.jpg"));
        assertThrows(ValidationException.class, () -> extras.buildRemoteSplashUrl("https://dood.re/e/abc123?c_poster=https://evil.com/x.jpg", "https://a.com/p.jpg"));
        assertThrows(ValidationException.class, () -> extras.buildRemoteSplashUrl("https://dood.re/e/abc123#frag", "https://a.com/p.jpg"));
        assertThrows(ValidationException.class, () -> extras.buildRemoteSplashUrl("//dood.li/e/abc123?foo=1", "https://a.com/p.jpg"));
        assertThrows(ValidationException.class, () -> extras.buildRemoteSplashUrl("https://dood.re/e/abc123?", "https://a.com/p.jpg"));
        assertThrows(ValidationException.class, () -> extras.buildRemoteSplashUrl("https://dood.re/e/abc123#", "https://a.com/p.jpg"));
        assertThrows(ValidationException.class, () -> extras.buildRemoteSplashUrl("/e/abc/extra", "https://a.com/p.jpg"));
        assertThrows(ValidationException.class, () -> extras.buildRemoteSplashUrl("abc 123", "https://a.com/p.jpg"));
        assertThrows(ValidationException.class, () -> extras.buildRemoteSplashUrl("/d/abc123", "https://a.com/p.jpg"));
        assertThrows(ValidationException.class, () -> extras.buildRemoteSplashUrl("abc123", "ftp://a.com/p.jpg"));
        assertThrows(ValidationException.class, () -> extras.buildEmbedUrl("abc123",
                new EmbedUrlOptions(
                        null,
                        List.of(new SubtitleTrack("https://a.com/en.vtt", "EN")),
                        "https://a.com/subs.json")));
    }

    @Test
    void validatesCreatedTimestampMinutesRangeDatesAndActions() {
        HttpTransport okTransport = new HttpTransport() {
            @Override
            public HttpResponse get(String path, Map<String, String> query, boolean idempotent) {
                return new HttpResponse(200, "{\"msg\":\"OK\",\"status\":200,\"result\":{\"total_pages\":1,\"results_total\":\"0\",\"results\":0,\"files\":[]}}");
            }

            @Override
            public HttpResponse postMultipart(String absoluteUrl, Map<String, String> fields, MultipartFilePart filePart) {
                throw new AssertionError("No POST expected");
            }
        };

        try (DoodStreamClient client = new DoodStreamClient(DoodStreamConfig.builder("sk_test_val")
                .httpTransport(okTransport)
                .retryPolicy(RetryPolicy.NO_RETRY)
                .build())) {
            // Valid created formats: calendar timestamp and non-negative integer minutes ago
            assertNotNull(client.files().list(new ListFilesOptions(1, 200, "0", "2024-02-29 23:59:59")));
            assertNotNull(client.files().list(new ListFilesOptions(1, 1, "0", "0")));
            assertNotNull(client.files().list(new ListFilesOptions(1, 10, "0", "60")));

            // Invalid created formats
            assertThrows(ValidationException.class, () -> client.files().list(new ListFilesOptions(null, null, null, "2025-13-01 00:00:00")));
            assertThrows(ValidationException.class, () -> client.files().list(new ListFilesOptions(null, null, null, "2025-02-30 12:00:00")));
            assertThrows(ValidationException.class, () -> client.files().list(new ListFilesOptions(null, null, null, "2025-01-01 24:00:00")));
            assertThrows(ValidationException.class, () -> client.files().list(new ListFilesOptions(null, null, null, "-5")));
            assertThrows(ValidationException.class, () -> client.files().list(new ListFilesOptions(null, null, null, "yesterday")));

            // per_page bounds
            assertThrows(ValidationException.class, () -> client.files().list(new ListFilesOptions(1, 0, null, null)));
            assertThrows(ValidationException.class, () -> client.files().list(new ListFilesOptions(1, 201, null, null)));

            // ISO dates
            assertThrows(ValidationException.class, () -> client.account().getStats(new AccountStatsOptions(null, "2025-02-30", null)));
            assertThrows(ValidationException.class, () -> client.account().getStats(new AccountStatsOptions(0, null, null)));

            // Empty actions & file codes
            assertThrows(ValidationException.class, () -> client.remoteUpload().performActions(new RemoteUploadActionOptions(false, false, false, null)));
            assertThrows(ValidationException.class, () -> client.files().checkStatus(List.of()));
            assertThrows(ValidationException.class, () -> client.files().getInfo(List.of("ok", " ")));
        }
    }
}
