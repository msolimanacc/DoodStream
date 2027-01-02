package io.github.msolimanacc.doodstream

import io.github.msolimanacc.doodstream.application.ExtrasService
import io.github.msolimanacc.doodstream.domain.DoodStreamConfig
import io.github.msolimanacc.doodstream.domain.EmbedUrlOptions
import io.github.msolimanacc.doodstream.domain.SubtitleTrack
import io.github.msolimanacc.doodstream.domain.ValidationException
import kotlinx.coroutines.test.runTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertTrue

class ExtrasAndValidationTest {

    private val extras = ExtrasService("https://dood.so/")

    @Test
    fun extrasRewritesMirrorOriginAndEncodesCodeAndParams() {
        val poster = "https://cdn.example.com/poster.jpg"
        assertEquals(
            "https://dood.so/e/abc123?c_poster=https%3A%2F%2Fcdn.example.com%2Fposter.jpg",
            extras.buildRemoteSplashUrl("https://dood.re/e/abc123", poster),
        )
        assertEquals(
            "https://dood.so/e/abc%25123?c_poster=https%3A%2F%2Fcdn.example.com%2Fposter.jpg",
            extras.buildRemoteSplashUrl("/e/abc%123", poster),
        )
        assertEquals(
            "https://dood.so/e/abc123?c1_file=https%3A%2F%2Fcdn.example.com%2Fen.srt&c1_label=English&c2_file=https%3A%2F%2Fcdn.example.com%2Far.srt&c2_label=Arabic",
            extras.buildRemoteSubtitlesUrl(
                "abc123",
                listOf(
                    SubtitleTrack("https://cdn.example.com/en.srt", "English"),
                    SubtitleTrack("https://cdn.example.com/ar.srt", "Arabic"),
                ),
            ),
        )
        assertEquals(
            "https://dood.so/e/abc123?subtitle_json=https%3A%2F%2Fcdn.example.com%2Fsubs.json",
            extras.buildRemoteSubtitleJsonUrl("https://dood.la/e/abc123", "https://cdn.example.com/subs.json"),
        )
        val combined = extras.buildEmbedUrl(
            "/e/abc123",
            EmbedUrlOptions(
                posterUrl = poster,
                subtitles = listOf(SubtitleTrack("https://cdn.example.com/en.srt", "English")),
            ),
        )
        assertTrue(combined.startsWith("https://dood.so/e/abc123?c_poster="))
        assertTrue(combined.contains("&c1_file="))
    }

    @Test
    fun extrasRejectsBadInputsAndMutuallyExclusiveSubtitleOptions() {
        val poster = "https://cdn.example.com/poster.jpg"
        // Internal whitespace checked before URI parsing
        assertFailsWith<ValidationException> { extras.buildRemoteSplashUrl("https://dood.re/e/abc 123", poster) }
        assertFailsWith<ValidationException> { extras.buildRemoteSplashUrl("abc\t123", poster) }
        // Query or fragment rejected (even empty trailing ? / #)
        assertFailsWith<ValidationException> { extras.buildRemoteSplashUrl("https://dood.re/e/abc123?", poster) }
        assertFailsWith<ValidationException> { extras.buildRemoteSplashUrl("https://dood.re/e/abc123#", poster) }
        assertFailsWith<ValidationException> { extras.buildRemoteSplashUrl("https://dood.re/e/abc123?x=1", poster) }
        assertFailsWith<ValidationException> { extras.buildRemoteSplashUrl("/e/abc123#frag", poster) }
        assertFailsWith<ValidationException> { extras.buildRemoteSplashUrl("abc123?", poster) }
        // Non-/e/ absolute URLs and extra segments rejected
        assertFailsWith<ValidationException> { extras.buildRemoteSplashUrl("https://dood.re/d/abc123", poster) }
        assertFailsWith<ValidationException> { extras.buildRemoteSplashUrl("https://dood.re/e/abc123/extra", poster) }
        assertFailsWith<ValidationException> { extras.buildRemoteSplashUrl("/e/abc123/", poster) }
        assertFailsWith<ValidationException> { extras.buildRemoteSplashUrl("/d/abc123", poster) }
        assertFailsWith<ValidationException> { extras.buildRemoteSplashUrl("ftp://dood.re/e/abc123", poster) }
        // Simultaneous subtitles + subtitleJsonUrl rejected
        assertFailsWith<ValidationException> {
            extras.buildEmbedUrl(
                "abc123",
                EmbedUrlOptions(
                    subtitles = listOf(SubtitleTrack("https://cdn.example.com/en.srt", "English")),
                    subtitleJsonUrl = "https://cdn.example.com/subs.json",
                ),
            )
        }
    }

    @Test
    fun createdFilterStrictCalendarValidationAndMinutesAgo() = runTest {
        val mock = MockHttpTransport(getHandler = { okResponse(readFixture("file_list.json")) })
        val client = DoodStreamClient(DoodStreamConfig(apiKey = TEST_API_KEY, transport = mock))

        // Valid calendar dates (including leap day) and minutes ago
        client.files.list(created = "2024-02-29 23:59:59")
        client.files.list(created = "0")
        client.files.list(created = "120")
        client.files.list(createdMinutesAgo = 0)

        // Invalid calendar dates
        assertFailsWith<ValidationException> { client.files.list(created = "2026-13-01 00:00:00") }
        assertFailsWith<ValidationException> { client.files.list(created = "2026-02-30 00:00:00") }
        assertFailsWith<ValidationException> { client.files.list(created = "2025-02-29 00:00:00") }
        assertFailsWith<ValidationException> { client.files.list(created = "2026-01-01 24:00:00") }
        assertFailsWith<ValidationException> { client.files.list(created = "2026-01-01 12:60:00") }
        assertFailsWith<ValidationException> { client.files.list(created = "2026-01-01 12:00:60") }
        assertFailsWith<ValidationException> { client.files.list(created = "-5") }
        assertFailsWith<ValidationException> { client.files.list(createdMinutesAgo = -1) }
        assertFailsWith<ValidationException> { client.files.list(created = "\u0661\u0660") }
        assertFailsWith<ValidationException> { client.files.list(perPage = 201) }
        assertFailsWith<ValidationException> { client.files.list(perPage = 0) }
    }

    @Test
    fun configAndServiceInputValidation() = runTest {
        assertFailsWith<ValidationException> { DoodStreamConfig(apiKey = "   ") }
        assertFailsWith<ValidationException> { DoodStreamConfig(apiKey = TEST_API_KEY, baseUrl = "ftp://bad.host") }
        assertFailsWith<ValidationException> { DoodStreamConfig(apiKey = TEST_API_KEY, baseUrl = "https://doodapi.co/api?foo=1") }
        assertFailsWith<ValidationException> { DoodStreamConfig(apiKey = TEST_API_KEY, baseUrl = "https://doodapi.co/api#frag") }
        assertFailsWith<ValidationException> { DoodStreamConfig(apiKey = TEST_API_KEY, embedBaseUrl = "javascript:1") }
        assertFailsWith<ValidationException> { DoodStreamConfig(apiKey = TEST_API_KEY, embedBaseUrl = "https://dood.so?") }
        assertFailsWith<ValidationException> { DoodStreamConfig(apiKey = TEST_API_KEY, embedBaseUrl = "https://dood.so#") }

        val client = DoodStreamClient(DoodStreamConfig(apiKey = TEST_API_KEY, transport = MockHttpTransport()))
        assertFailsWith<ValidationException> { client.account.getStats(fromDate = "2026-02-30") }
        assertFailsWith<ValidationException> { client.account.getStats(last = 0) }
        assertFailsWith<ValidationException> { client.files.checkStatus(emptyList()) }
        assertFailsWith<ValidationException> { client.remoteUpload.add("not-a-url") }
    }
}
