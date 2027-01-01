"""Tests for zero-network ExtrasService and pre-network boundary validation."""

from __future__ import annotations

import io
from urllib.parse import parse_qs, urlparse

import httpx
import pytest

from conftest import TEST_API_KEY
from doodstream_sdk import (
    AuthenticationError,
    DoodStreamClient,
    DoodStreamConfig,
    EmbedUrlOptions,
    ExtrasService,
    RetryPolicy,
    SubtitleTrack,
    ValidationError,
)


def _no_network_client(*, embed_base_url: str = "https://dood.so/") -> DoodStreamClient:
    def fail(request: httpx.Request) -> httpx.Response:
        raise AssertionError(f"Unexpected network request: {request.method} {request.url}")

    return DoodStreamClient(
        config=DoodStreamConfig(api_key=TEST_API_KEY, embed_base_url=embed_base_url),
        transport=httpx.MockTransport(fail),
    )


def test_extras_builders_zero_network_and_mirror_origin_rewrite() -> None:
    with _no_network_client(embed_base_url="https://embed.custom.example/") as client:
        for raw in ["abc123", "/e/abc123", "https://dood.re/e/abc123", "https://dood.la/e/abc123?foo=1"]:
            splash = client.extras.build_remote_splash_url(raw, "https://cdn.example/poster.jpg")
            assert splash == (
                "https://embed.custom.example/e/abc123"
                "?c_poster=https%3A%2F%2Fcdn.example%2Fposter.jpg"
            )

        subs = client.extras.build_remote_subtitles_url(
            "https://dood.re/e/abc123",
            [
                SubtitleTrack(file_url="https://cdn.example/en.vtt", label="English"),
                SubtitleTrack(file_url="https://cdn.example/ar.vtt", label="Arabic (EG)"),
            ],
        )
        assert subs.startswith("https://embed.custom.example/e/abc123?")
        parsed = parse_qs(urlparse(subs).query)
        assert parsed["c1_file"] == ["https://cdn.example/en.vtt"]
        assert parsed["c1_label"] == ["English"]
        assert parsed["c2_file"] == ["https://cdn.example/ar.vtt"]
        assert parsed["c2_label"] == ["Arabic (EG)"]

        sub_json = client.extras.build_remote_subtitle_json_url(
            "/e/abc123", "https://cdn.example/subs.json"
        )
        assert sub_json == (
            "https://embed.custom.example/e/abc123"
            "?subtitle_json=https%3A%2F%2Fcdn.example%2Fsubs.json"
        )

        combined = client.extras.build_embed_url(
            "https://dood.to/e/abc123",
            EmbedUrlOptions(
                poster_url="https://cdn.example/p.jpg",
                subtitles=[SubtitleTrack(file_url="https://cdn.example/en.vtt", label="EN")],
            ),
        )
        assert "c_poster=" in combined
        assert "c1_file=" in combined
        assert "c1_label=EN" in combined

        combined_json = client.extras.build_embed_url(
            "abc123",
            poster_url="https://cdn.example/p.jpg",
            subtitle_json_url="https://cdn.example/subs.json",
        )
        assert "c_poster=" in combined_json
        assert "subtitle_json=" in combined_json

        plain = client.extras.build_embed_url("abc123")
        assert plain == "https://embed.custom.example/e/abc123"


@pytest.mark.parametrize(
    "bad_input",
    [
        "",
        "   ",
        "/e/",
        "https://dood.re/d/abc123",
        "https://dood.re/e/abc/def",
        "abc/def",
        "abc def",
        "javascript:alert(1)",
        "ftp://dood.re/e/abc123",
    ],
)
def test_extras_rejects_invalid_file_codes_and_paths(bad_input: str) -> None:
    extras = ExtrasService()
    with pytest.raises(ValidationError):
        extras.build_remote_splash_url(bad_input, "https://cdn.example/p.jpg")


def test_extras_rejects_mutually_exclusive_subtitles_and_subtitle_json_url() -> None:
    extras = ExtrasService()
    with pytest.raises(ValidationError):
        extras.build_embed_url(
            "abc123",
            EmbedUrlOptions(
                subtitles=[SubtitleTrack(file_url="https://cdn.example/en.vtt", label="EN")],
                subtitle_json_url="https://cdn.example/subs.json",
            ),
        )

    with pytest.raises(ValidationError):
        extras.build_remote_subtitles_url("abc123", [])


def test_config_and_service_boundary_validation_happens_before_network() -> None:
    with pytest.raises(AuthenticationError):
        DoodStreamConfig(api_key="   ")

    with pytest.raises(ValidationError):
        DoodStreamConfig(api_key=TEST_API_KEY, base_url="ftp://invalid")

    with pytest.raises(ValidationError):
        DoodStreamConfig(api_key=TEST_API_KEY, timeout=0)

    with pytest.raises(ValidationError):
        DoodStreamConfig(api_key=TEST_API_KEY, retry_policy=RetryPolicy(max_retries=-1))

    with _no_network_client() as client:
        with pytest.raises(ValidationError):
            client.account.get_stats(from_date="2027-02-30")
        with pytest.raises(ValidationError):
            client.account.get_stats(to_date="2027-1-1")
        with pytest.raises(ValidationError):
            client.account.get_stats(last=0)
        with pytest.raises(ValidationError):
            client.account.get_stats(last=True)  # type: ignore[arg-type]
        with pytest.raises(ValidationError):
            client.account.get_dmca_list(per_page=0)
        with pytest.raises(ValidationError):
            client.files.list(per_page=201)
        with pytest.raises(ValidationError):
            client.files.list(page=0)
        with pytest.raises(ValidationError):
            client.files.list(created=-5)
        with pytest.raises(ValidationError):
            client.files.list(created="")
        with pytest.raises(ValidationError):
            client.files.list(created=True)  # type: ignore[arg-type]
        with pytest.raises(ValidationError):
            client.files.check_status([])
        with pytest.raises(ValidationError):
            client.files.check_status(["ok", "  "])
        with pytest.raises(ValidationError):
            client.files.get_info("")
        with pytest.raises(ValidationError):
            client.files.get_images("")
        with pytest.raises(ValidationError):
            client.files.rename("", "t")
        with pytest.raises(ValidationError):
            client.files.move("abc", "")
        with pytest.raises(ValidationError):
            client.files.search("  ")
        with pytest.raises(ValidationError):
            client.folders.create("")
        with pytest.raises(ValidationError):
            client.folders.rename("", "name")
        with pytest.raises(ValidationError):
            client.remote_upload.add("not-a-url")
        with pytest.raises(ValidationError):
            client.remote_upload.get_status("")
        with pytest.raises(ValidationError):
            client.remote_upload.perform_actions()
        with pytest.raises(ValidationError):
            client.upload.clone_file("")
        with pytest.raises(ValidationError):
            client.upload.upload_file()  # no source
        with pytest.raises(ValidationError):
            client.upload.upload_file(
                file_obj=io.BytesIO(b"a"),
                stream_factory=lambda: io.BytesIO(b"a"),
                filename="a.mp4",
            )
        with pytest.raises(ValidationError):
            client.upload.upload_file(file_obj=io.BytesIO(b"a"))  # missing filename
        with pytest.raises(ValidationError):
            client.upload.upload_to_server(
                "not-a-url", file_obj=io.BytesIO(b"a"), filename="a.mp4"
            )


@pytest.mark.parametrize(
    "bad_created",
    [
        "not-a-date",
        "2026-13-01 00:00:00",
        "2026-02-30 10:00:00",
        "2026-12-31 25:00:00",
        "2026-1-1 00:00:00",
        "2026-12-31",
        "2026-12-31T12:30:00",
    ],
)
def test_files_list_rejects_invalid_created_timestamp(bad_created: str) -> None:
    with _no_network_client() as client:
        with pytest.raises(ValidationError):
            client.files.list(created=bad_created)


def test_files_list_accepts_valid_created_timestamp_and_non_negative_minutes() -> None:
    seen_queries: list[dict[str, list[str]]] = []

    def handler(request: httpx.Request) -> httpx.Response:
        seen_queries.append(parse_qs(urlparse(str(request.url)).query))
        return httpx.Response(
            200,
            headers={"content-type": "application/json"},
            json={
                "msg": "OK",
                "status": 200,
                "result": {
                    "total_pages": 0,
                    "results_total": 0,
                    "results": 0,
                    "files": [],
                },
            },
        )

    with DoodStreamClient(
        config=DoodStreamConfig(api_key=TEST_API_KEY),
        transport=httpx.MockTransport(handler),
    ) as client:
        client.files.list(created="2026-12-31 12:30:00")
        client.files.list(created=0)
        client.files.list(created=15)

    assert seen_queries[0]["created"] == ["2026-12-31 12:30:00"]
    assert seen_queries[1]["created"] == ["0"]
    assert seen_queries[2]["created"] == ["15"]
