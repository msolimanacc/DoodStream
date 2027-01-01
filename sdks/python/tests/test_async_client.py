"""AsyncDoodStreamClient tests covering key endpoints, retry, streaming upload, and extras."""

from __future__ import annotations

import io
from pathlib import Path

import httpx
import pytest

from conftest import TEST_API_KEY, json_response
from doodstream_sdk import (
    ApiError,
    AsyncDoodStreamClient,
    DoodStreamConfig,
    RateLimitError,
    RetryPolicy,
)


async def test_async_client_key_endpoints_and_context_manager() -> None:
    def handler(request: httpx.Request) -> httpx.Response:
        if request.url.path == "/api/account/info":
            return json_response("account_info_unlimited_storage.json")
        if request.url.path == "/api/folder/list":
            return json_response("folder_list_only_folders_missing_files.json")
        if request.url.path == "/api/file/list":
            return json_response("file_list_public_field.json")
        if request.url.path == "/api/urlupload/actions":
            return json_response("remote_upload_actions.json")
        if request.url.path == "/api/search/videos":
            return json_response("search_videos_doc_string_true.json")
        if request.url.path == "/api/file/rename":
            return json_response("file_rename.json")
        raise AssertionError(f"Unexpected path: {request.url.path}")

    async def noop_sleep(_: float) -> None:
        return None

    async with AsyncDoodStreamClient(
        config=DoodStreamConfig(
            api_key=TEST_API_KEY,
            retry_policy=RetryPolicy(max_retries=1, base_delay=0.0, jitter_factor=0.0),
        ),
        transport=httpx.MockTransport(handler),
        sleeper=noop_sleep,
    ) as client:
        info = await client.account.get_info()
        assert info.is_storage_unlimited is True
        assert info.storage_left is None

        contents = await client.folders.list(only_folders=True)
        assert contents.files == []

        page = await client.files.list()
        assert len(page.files) == 2
        assert page.files[0].is_public is True
        assert page.files[1].is_public is False

        action = await client.remote_upload.restart_errors()
        assert action.msg == "Errors restarted"
        assert await client.files.search("none") == []
        assert await client.files.rename("xxx", "Updated") is True

        # Extras are pure and synchronous on async client too
        url = client.extras.build_remote_splash_url("abc", "https://cdn.example/poster.jpg")
        assert url == "https://dood.so/e/abc?c_poster=https%3A%2F%2Fcdn.example%2Fposter.jpg"


async def test_async_client_retries_429_and_idempotent_503() -> None:
    attempts = {"info": 0, "rename": 0}
    delays: list[float] = []

    def handler(request: httpx.Request) -> httpx.Response:
        if request.url.path == "/api/account/info":
            attempts["info"] += 1
            if attempts["info"] == 1:
                return json_response("error_rate_limit_429_string_status.json")
            if attempts["info"] == 2:
                return httpx.Response(503, text="Service Unavailable")
            return json_response("account_info.json")
        if request.url.path == "/api/file/rename":
            attempts["rename"] += 1
            return httpx.Response(503, text="Service Unavailable")
        raise AssertionError(f"Unexpected path: {request.url.path}")

    async def fake_sleep(seconds: float) -> None:
        delays.append(seconds)

    async with AsyncDoodStreamClient(
        config=DoodStreamConfig(
            api_key=TEST_API_KEY,
            retry_policy=RetryPolicy(max_retries=3, base_delay=0.5, jitter_factor=0.0),
        ),
        transport=httpx.MockTransport(handler),
        sleeper=fake_sleep,
    ) as client:
        info = await client.account.get_info()
        assert info.email == "email@test.com"
        assert attempts["info"] == 3
        assert delays == [0.5, 1.0]

        with pytest.raises(ApiError) as exc_info:
            await client.files.rename("abc", "new")
        assert exc_info.value.status == 503
        assert attempts["rename"] == 1


async def test_async_client_streaming_upload_file_and_retry(tmp_path: Path) -> None:
    video = tmp_path / "async_clip.mp4"
    video.write_bytes(b"async-video-payload")

    server_calls = 0
    upload_calls = 0

    def handler(request: httpx.Request) -> httpx.Response:
        nonlocal server_calls, upload_calls
        if request.url.path == "/api/upload/server":
            server_calls += 1
            return json_response("upload_server.json")
        if request.url.path == "/upload/01":
            upload_calls += 1
            body = request.read()
            assert b"async-video-payload" in body
            if upload_calls == 1:
                return json_response("error_rate_limit_429_string_status.json", status_code=429)
            return json_response("upload_local_file.json")
        raise AssertionError(f"Unexpected request: {request.method} {request.url}")

    async def noop_sleep(_: float) -> None:
        return None

    async with AsyncDoodStreamClient(
        config=DoodStreamConfig(
            api_key=TEST_API_KEY,
            retry_policy=RetryPolicy(max_retries=2, base_delay=0.1, jitter_factor=0.0),
        ),
        transport=httpx.MockTransport(handler),
        sleeper=noop_sleep,
    ) as client:
        uploaded = await client.upload.upload_file(video)
        assert len(uploaded) == 1
        assert uploaded[0].file_code == "xxx"
        assert server_calls == 1
        assert upload_calls == 2

    # Non-replayable file_obj does not retry on 429
    upload_calls = 0
    async with AsyncDoodStreamClient(
        config=DoodStreamConfig(
            api_key=TEST_API_KEY,
            retry_policy=RetryPolicy(max_retries=3, base_delay=0.1, jitter_factor=0.0),
        ),
        transport=httpx.MockTransport(handler),
        sleeper=noop_sleep,
    ) as client:
        with pytest.raises(RateLimitError):
            await client.upload.upload_file(file_obj=io.BytesIO(b"async-video-payload"), filename="a.mp4")
        assert upload_calls == 1
