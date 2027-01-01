"""Tests for streaming multipart uploads and 429 replayability rules."""

from __future__ import annotations

import io
from pathlib import Path

import httpx
import pytest

from conftest import TEST_API_KEY, json_response
from doodstream_sdk import (
    DoodStreamClient,
    DoodStreamConfig,
    RateLimitError,
    RetryPolicy,
)


class NonSeekableChunkedStream(io.RawIOBase):
    """Non-seekable stream that fails if read() is called without a bounded chunk size."""

    def __init__(self, data: bytes) -> None:
        self._data = data
        self._pos = 0
        self.read_sizes: list[int] = []
        self.closed_flag = False

    def readable(self) -> bool:
        return True

    def seekable(self) -> bool:
        return False

    def read(self, size: int = -1) -> bytes:
        if size is None or size < 0:
            raise AssertionError("Must stream in bounded chunks instead of buffering whole stream!")
        self.read_sizes.append(size)
        if self._pos >= len(self._data):
            return b""
        chunk = self._data[self._pos : self._pos + size]
        self._pos += len(chunk)
        return chunk

    def close(self) -> None:
        self.closed_flag = True
        super().close()


def test_non_seekable_stream_is_streamed_in_chunks_and_not_retried_on_429() -> None:
    payload = b"0123456789abcdef" * 8000  # 128 KiB
    stream = NonSeekableChunkedStream(payload)
    upload_calls = 0

    def handler(request: httpx.Request) -> httpx.Response:
        nonlocal upload_calls
        if request.url.path == "/api/upload/server":
            return json_response("upload_server.json")
        upload_calls += 1
        body = request.read()
        assert payload in body
        return json_response("error_rate_limit_429_string_status.json", status_code=429)

    with DoodStreamClient(
        config=DoodStreamConfig(
            api_key=TEST_API_KEY,
            retry_policy=RetryPolicy(max_retries=3, base_delay=0.0, jitter_factor=0.0),
        ),
        transport=httpx.MockTransport(handler),
        sleeper=lambda _: None,
    ) as client:
        with pytest.raises(RateLimitError):
            client.upload.upload_file(file_obj=stream, filename="big.mp4")

    assert upload_calls == 1
    assert len(stream.read_sizes) >= 2
    assert all(0 < n <= 65536 for n in stream.read_sizes)


def test_stream_factory_retries_429_and_reuses_upload_server_url() -> None:
    server_calls = 0
    upload_calls = 0
    created_streams: list[NonSeekableChunkedStream] = []

    def factory() -> io.IOBase:
        s = NonSeekableChunkedStream(b"stream-factory-payload")
        created_streams.append(s)
        return s

    def handler(request: httpx.Request) -> httpx.Response:
        nonlocal server_calls, upload_calls
        if request.url.path == "/api/upload/server":
            server_calls += 1
            return json_response("upload_server.json")
        upload_calls += 1
        body = request.read()
        assert b"stream-factory-payload" in body
        if upload_calls < 3:
            return json_response("error_rate_limit_429_string_status.json", status_code=200)
        return json_response("upload_local_file.json")

    with DoodStreamClient(
        config=DoodStreamConfig(
            api_key=TEST_API_KEY,
            retry_policy=RetryPolicy(max_retries=3, base_delay=0.0, jitter_factor=0.0),
        ),
        transport=httpx.MockTransport(handler),
        sleeper=lambda _: None,
    ) as client:
        uploaded = client.upload.upload_file(stream_factory=factory, filename="factory.mp4")

    assert len(uploaded) == 1
    assert server_calls == 1
    assert upload_calls == 3
    assert len(created_streams) == 3
    assert all(s.closed_flag for s in created_streams)


def test_file_path_retries_429_and_reuses_upload_server_url(tmp_path: Path) -> None:
    video = tmp_path / "sample.mp4"
    video.write_bytes(b"file-path-video-bytes")
    server_calls = 0
    upload_calls = 0

    def handler(request: httpx.Request) -> httpx.Response:
        nonlocal server_calls, upload_calls
        if request.url.path == "/api/upload/server":
            server_calls += 1
            return json_response("upload_server.json")
        upload_calls += 1
        body = request.read()
        assert b"file-path-video-bytes" in body
        assert b'filename="sample.mp4"' in body
        if upload_calls == 1:
            return json_response("error_rate_limit_429_string_status.json", status_code=429)
        return json_response("upload_local_file.json")

    with DoodStreamClient(
        config=DoodStreamConfig(
            api_key=TEST_API_KEY,
            retry_policy=RetryPolicy(max_retries=2, base_delay=0.0, jitter_factor=0.0),
        ),
        transport=httpx.MockTransport(handler),
        sleeper=lambda _: None,
    ) as client:
        uploaded = client.upload.upload_file(video)

    assert len(uploaded) == 1
    assert server_calls == 1
    assert upload_calls == 2


def test_upload_server_step4_429_is_retried_before_upload() -> None:
    server_calls = 0
    upload_calls = 0

    def handler(request: httpx.Request) -> httpx.Response:
        nonlocal server_calls, upload_calls
        if request.url.path == "/api/upload/server":
            server_calls += 1
            if server_calls == 1:
                return json_response("error_rate_limit_429_string_status.json", status_code=429)
            return json_response("upload_server.json")
        upload_calls += 1
        return json_response("upload_local_file.json")

    with DoodStreamClient(
        config=DoodStreamConfig(
            api_key=TEST_API_KEY,
            retry_policy=RetryPolicy(max_retries=2, base_delay=0.0, jitter_factor=0.0),
        ),
        transport=httpx.MockTransport(handler),
        sleeper=lambda _: None,
    ) as client:
        uploaded = client.upload.upload_file(file_obj=io.BytesIO(b"hello"), filename="h.mp4")

    assert len(uploaded) == 1
    assert server_calls == 2
    assert upload_calls == 1
