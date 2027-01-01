"""Tests for idempotency-safe retry matrix, Retry-After parsing, rate-limiter hook, and API-key redaction."""

from __future__ import annotations

import io
import traceback
from email.utils import format_datetime
from datetime import datetime, timedelta, timezone

import httpx
import pytest

from conftest import TEST_API_KEY, json_response, raw_json_response
from doodstream_sdk import (
    ApiError,
    DoodStreamClient,
    DoodStreamConfig,
    NetworkError,
    RateLimitError,
    RetryPolicy,
)
from doodstream_sdk.infrastructure.http_transport import parse_retry_after
from doodstream_sdk.infrastructure.redact import redact_api_key

IDEMPOTENT_CALLS = [
    ("account/info", lambda c: c.account.get_info()),
    ("account/stats", lambda c: c.account.get_stats()),
    ("dmca/list", lambda c: c.account.get_dmca_list()),
    ("upload/server", lambda c: c.upload.get_upload_server()),
    ("urlupload/list", lambda c: c.remote_upload.list()),
    ("urlupload/status", lambda c: c.remote_upload.get_status("abc")),
    ("urlupload/slots", lambda c: c.remote_upload.get_slots()),
    ("folder/list", lambda c: c.folders.list()),
    ("file/list", lambda c: c.files.list()),
    ("file/check", lambda c: c.files.check_status("abc")),
    ("file/info", lambda c: c.files.get_info("abc")),
    ("file/image", lambda c: c.files.get_images("abc")),
    ("search/videos", lambda c: c.files.search("abc")),
]

MUTATING_CALLS = [
    ("folder/create", lambda c: c.folders.create("f")),
    ("folder/rename", lambda c: c.folders.rename("1", "f")),
    ("file/rename", lambda c: c.files.rename("abc", "t")),
    ("file/move", lambda c: c.files.move("abc", "0")),
    ("file/clone", lambda c: c.upload.clone_file("abc")),
    ("upload/url", lambda c: c.remote_upload.add("https://example.com/v.mp4")),
    ("urlupload/actions", lambda c: c.remote_upload.restart_errors()),
]


@pytest.mark.parametrize("endpoint,invoke", IDEMPOTENT_CALLS)
def test_503_retried_on_all_13_idempotent_read_endpoints(endpoint: str, invoke) -> None:
    attempts = 0
    delays: list[float] = []

    def handler(request: httpx.Request) -> httpx.Response:
        nonlocal attempts
        attempts += 1
        return httpx.Response(503, text="Service Unavailable")

    with DoodStreamClient(
        config=DoodStreamConfig(
            api_key=TEST_API_KEY,
            retry_policy=RetryPolicy(max_retries=2, base_delay=0.5, jitter_factor=0.0),
        ),
        transport=httpx.MockTransport(handler),
        sleeper=delays.append,
    ) as client:
        with pytest.raises(ApiError) as exc_info:
            invoke(client)
        assert exc_info.value.status == 503
    assert attempts == 3, f"expected 3 attempts for idempotent {endpoint}"
    assert delays == [0.5, 1.0]


@pytest.mark.parametrize("endpoint,invoke", MUTATING_CALLS)
def test_503_never_retried_on_mutating_gets(endpoint: str, invoke) -> None:
    attempts = 0

    def handler(request: httpx.Request) -> httpx.Response:
        nonlocal attempts
        attempts += 1
        return httpx.Response(503, text="Service Unavailable")

    with DoodStreamClient(
        config=DoodStreamConfig(
            api_key=TEST_API_KEY,
            retry_policy=RetryPolicy(max_retries=3, base_delay=0.1, jitter_factor=0.0),
        ),
        transport=httpx.MockTransport(handler),
        sleeper=lambda _: None,
    ) as client:
        with pytest.raises(ApiError) as exc_info:
            invoke(client)
        assert exc_info.value.status == 503
    assert attempts == 1, f"must NOT retry 503 on mutating {endpoint}"


@pytest.mark.parametrize("endpoint,invoke", IDEMPOTENT_CALLS + MUTATING_CALLS)
def test_429_retried_on_all_20_get_endpoints(endpoint: str, invoke) -> None:
    attempts = 0

    def handler(request: httpx.Request) -> httpx.Response:
        nonlocal attempts
        attempts += 1
        return json_response("error_rate_limit_429_string_status.json", status_code=200)

    with DoodStreamClient(
        config=DoodStreamConfig(
            api_key=TEST_API_KEY,
            retry_policy=RetryPolicy(max_retries=2, base_delay=0.0, jitter_factor=0.0),
        ),
        transport=httpx.MockTransport(handler),
        sleeper=lambda _: None,
    ) as client:
        with pytest.raises(RateLimitError):
            invoke(client)
    assert attempts == 3, f"expected 429 retry on {endpoint}"


def test_retry_after_seconds_and_http_date_and_rate_limiter_hook() -> None:
    delays: list[float] = []
    acquired = 0

    class CountingLimiter:
        def acquire(self) -> None:
            nonlocal acquired
            acquired += 1

    future_dt = datetime.now(timezone.utc) + timedelta(seconds=5)
    http_date = format_datetime(future_dt, usegmt=True)
    responses = [
        httpx.Response(429, headers={"Retry-After": "3"}, text="Too Many Requests"),
        httpx.Response(429, headers={"Retry-After": http_date}, text="Too Many Requests"),
        json_response("account_info.json"),
    ]
    idx = 0

    def handler(_: httpx.Request) -> httpx.Response:
        nonlocal idx
        resp = responses[idx]
        idx += 1
        return resp

    with DoodStreamClient(
        config=DoodStreamConfig(
            api_key=TEST_API_KEY,
            retry_policy=RetryPolicy(max_retries=3, base_delay=0.5, jitter_factor=0.0),
            rate_limiter=CountingLimiter(),
        ),
        transport=httpx.MockTransport(handler),
        sleeper=delays.append,
    ) as client:
        info = client.account.get_info()
        assert info.email == "email@test.com"

    assert acquired == 3
    assert delays[0] == 3.0
    assert 1.0 <= delays[1] <= 6.0


def test_jitter_is_bounded_and_respects_max_delay() -> None:
    delays: list[float] = []

    def handler(_: httpx.Request) -> httpx.Response:
        return httpx.Response(503, text="Service Unavailable")

    with DoodStreamClient(
        config=DoodStreamConfig(
            api_key=TEST_API_KEY,
            retry_policy=RetryPolicy(
                max_retries=3,
                base_delay=0.5,
                max_delay=1.2,
                jitter_factor=0.25,
            ),
        ),
        transport=httpx.MockTransport(handler),
        sleeper=delays.append,
        random_fn=lambda: 1.0,
    ) as client:
        with pytest.raises(ApiError):
            client.account.get_info()

    assert delays == pytest.approx([0.625, 1.2, 1.2])


def test_api_key_redaction_in_config_errors_json_and_wrapped_exceptions() -> None:
    config = DoodStreamConfig(api_key=TEST_API_KEY)
    assert TEST_API_KEY not in repr(config)
    assert TEST_API_KEY not in str(config)
    assert "[REDACTED]" in repr(config)

    # Query param, JSON quotes preserved, bare upload query secret
    sample = (
        f"GET https://doodapi.co/api/account/info?key={TEST_API_KEY}&foo=1 "
        f'body={{"api_key":"{TEST_API_KEY}","key":"{TEST_API_KEY}"}} '
        f"POST https://cdn.cloudatacdn.com/upload/01?{TEST_API_KEY}"
    )
    redacted = redact_api_key(sample, TEST_API_KEY)
    assert TEST_API_KEY not in redacted
    assert '"api_key":"[REDACTED]"' in redacted
    assert '"key":"[REDACTED]"' in redacted
    assert "key=[REDACTED]&foo=1" in redacted
    assert "upload/01?[REDACTED]" in redacted

    # Generic JSON pattern redaction even without passing exact api_key
    generic = redact_api_key('{"api_key":"other_secret_123","key":"second_secret"}')
    assert "other_secret_123" not in generic
    assert "second_secret" not in generic
    assert '"api_key":"[REDACTED]"' in generic
    assert '"key":"[REDACTED]"' in generic

    # Wrapped httpx transport exception must NEVER leak key via str(), __cause__, or traceback
    def failing_handler(request: httpx.Request) -> httpx.Response:
        raise httpx.ConnectError(f"Failed connecting to {request.url}", request=request)

    with DoodStreamClient(
        config=DoodStreamConfig(api_key=TEST_API_KEY),
        transport=httpx.MockTransport(failing_handler),
    ) as client:
        with pytest.raises(NetworkError) as exc_info:
            client.account.get_info()

    err = exc_info.value
    assert TEST_API_KEY not in str(err)
    assert err.__cause__ is None
    assert err.__suppress_context__ is True
    formatted = "".join(traceback.format_exception(type(err), err, err.__traceback__))
    assert TEST_API_KEY not in formatted

    # Non-JSON API error body containing api_key is also redacted
    with DoodStreamClient(
        config=DoodStreamConfig(
            api_key=TEST_API_KEY,
            retry_policy=RetryPolicy(max_retries=0),
        ),
        transport=httpx.MockTransport(
            lambda _: raw_json_response(
                {"msg": f"Bad request for key={TEST_API_KEY}", "status": 400}
            )
        ),
    ) as client:
        with pytest.raises(ApiError) as api_exc:
            client.account.get_info()
    assert TEST_API_KEY not in str(api_exc.value)
    assert TEST_API_KEY not in (api_exc.value.api_message or "")

    # Upload POST 503 is never retried even for replayable stream factory
    upload_attempts = 0

    def upload_503(_: httpx.Request) -> httpx.Response:
        nonlocal upload_attempts
        upload_attempts += 1
        return httpx.Response(503, text="bad gateway")

    with DoodStreamClient(
        config=DoodStreamConfig(
            api_key=TEST_API_KEY,
            retry_policy=RetryPolicy(max_retries=3, base_delay=0.0, jitter_factor=0.0),
        ),
        transport=httpx.MockTransport(upload_503),
        sleeper=lambda _: None,
    ) as client:
        with pytest.raises(ApiError) as exc_info:
            client.upload.upload_to_server(
                "https://cdn.example/upload/01",
                stream_factory=lambda: io.BytesIO(b"data"),
                filename="video.mp4",
            )
    assert exc_info.value.status == 503
    assert upload_attempts == 1


@pytest.mark.parametrize("header_value", ["inf", "-inf", "+inf", "Infinity", "nan", "NaN"])
def test_parse_retry_after_rejects_non_finite_values(header_value: str) -> None:
    assert parse_retry_after(header_value) is None

    delays: list[float] = []
    responses = [
        httpx.Response(429, headers={"Retry-After": header_value}, text="Too Many Requests"),
        json_response("account_info.json"),
    ]
    idx = 0

    def handler(_: httpx.Request) -> httpx.Response:
        nonlocal idx
        resp = responses[idx]
        idx += 1
        return resp

    with DoodStreamClient(
        config=DoodStreamConfig(
            api_key=TEST_API_KEY,
            retry_policy=RetryPolicy(max_retries=1, base_delay=0.5, jitter_factor=0.0),
        ),
        transport=httpx.MockTransport(handler),
        sleeper=delays.append,
    ) as client:
        info = client.account.get_info()
        assert info.email == "email@test.com"

    assert delays == [0.5]


def test_search_videos_unexpected_string_redacts_exact_api_key() -> None:
    with DoodStreamClient(
        config=DoodStreamConfig(
            api_key=TEST_API_KEY,
            retry_policy=RetryPolicy(max_retries=0),
        ),
        transport=httpx.MockTransport(
            lambda _: raw_json_response(
                {
                    "msg": "OK",
                    "status": 200,
                    "result": f"unexpected failure for {TEST_API_KEY}",
                }
            )
        ),
    ) as client:
        with pytest.raises(ApiError) as exc_info:
            client.files.search("term")

    err = exc_info.value
    assert TEST_API_KEY not in str(err)
    assert "[REDACTED]" in str(err)
    assert err.body_snippet is not None
    assert TEST_API_KEY not in err.body_snippet
    assert "[REDACTED]" in err.body_snippet
