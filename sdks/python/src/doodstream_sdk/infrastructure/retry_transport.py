"""Idempotency-safe retry decorators shared across sync and async transports."""

from __future__ import annotations

import asyncio
import random
import time
from collections.abc import Mapping

from ..domain.config import RetryPolicy
from ..domain.ports import (
    AsyncHttpTransport,
    AsyncRateLimiter,
    AsyncSleeper,
    HttpResponse,
    HttpTransport,
    MultipartUploadRequest,
    RandomFn,
    RateLimiter,
    Sleeper,
)
from .parsers import try_read_envelope_status


def is_rate_limited(response: HttpResponse) -> bool:
    """Returns True for HTTP 429 or API-level envelope status 429."""
    if response.status_code == 429:
        return True
    return try_read_envelope_status(response.body) == 429


def should_retry_get(response: HttpResponse, *, is_idempotent: bool) -> bool:
    """Retries 429 on all GET endpoints and transient 5xx only on idempotent reads."""
    if is_rate_limited(response):
        return True
    if not is_idempotent:
        return False
    if 500 <= response.status_code <= 599:
        return True
    env_status = try_read_envelope_status(response.body)
    return env_status is not None and 500 <= env_status <= 599


def compute_retry_delay(
    policy: RetryPolicy,
    attempt: int,
    retry_after: float | None,
    random_fn: RandomFn,
) -> float:
    """Computes backoff delay honoring `Retry-After` or exponential backoff + jitter."""
    if retry_after is not None:
        return max(0.0, retry_after)
    if policy.base_delay <= 0:
        return 0.0
    exp_delay = policy.base_delay * (2**attempt)
    jitter = 1.0 + random_fn() * policy.jitter_factor if policy.jitter_factor > 0 else 1.0
    return min(exp_delay * jitter, policy.max_delay)


class RetryingHttpTransport:
    """Synchronous retry decorator enforcing the idempotency matrix."""

    def __init__(
        self,
        inner: HttpTransport,
        policy: RetryPolicy,
        *,
        sleeper: Sleeper | None = None,
        random_fn: RandomFn | None = None,
        rate_limiter: RateLimiter | None = None,
    ) -> None:
        self._inner = inner
        self._policy = policy
        self._sleeper = sleeper or time.sleep
        self._random_fn = random_fn or random.random
        self._rate_limiter = rate_limiter

    def get(
        self,
        path: str,
        query: Mapping[str, str | None],
        *,
        is_idempotent: bool,
    ) -> HttpResponse:
        attempt = 0
        while True:
            if self._rate_limiter is not None:
                self._rate_limiter.acquire()
            response = self._inner.get(path, query, is_idempotent=is_idempotent)
            if attempt >= self._policy.max_retries or not should_retry_get(
                response, is_idempotent=is_idempotent
            ):
                return response
            delay = compute_retry_delay(
                self._policy, attempt, response.retry_after, self._random_fn
            )
            self._sleeper(delay)
            attempt += 1

    def post_multipart(self, request: MultipartUploadRequest) -> HttpResponse:
        attempt = 0
        while True:
            if self._rate_limiter is not None:
                self._rate_limiter.acquire()
            response = self._inner.post_multipart(request)
            if (
                attempt >= self._policy.max_retries
                or not request.is_replayable
                or not is_rate_limited(response)
            ):
                return response
            delay = compute_retry_delay(
                self._policy, attempt, response.retry_after, self._random_fn
            )
            self._sleeper(delay)
            attempt += 1

    def close(self) -> None:
        self._inner.close()


class AsyncRetryingHttpTransport:
    """Asynchronous retry decorator enforcing the idempotency matrix."""

    def __init__(
        self,
        inner: AsyncHttpTransport,
        policy: RetryPolicy,
        *,
        sleeper: AsyncSleeper | None = None,
        random_fn: RandomFn | None = None,
        rate_limiter: AsyncRateLimiter | None = None,
    ) -> None:
        self._inner = inner
        self._policy = policy
        self._sleeper = sleeper or asyncio.sleep
        self._random_fn = random_fn or random.random
        self._rate_limiter = rate_limiter

    async def get(
        self,
        path: str,
        query: Mapping[str, str | None],
        *,
        is_idempotent: bool,
    ) -> HttpResponse:
        attempt = 0
        while True:
            if self._rate_limiter is not None:
                await self._rate_limiter.acquire()
            response = await self._inner.get(path, query, is_idempotent=is_idempotent)
            if attempt >= self._policy.max_retries or not should_retry_get(
                response, is_idempotent=is_idempotent
            ):
                return response
            delay = compute_retry_delay(
                self._policy, attempt, response.retry_after, self._random_fn
            )
            await self._sleeper(delay)  # type: ignore[misc]
            attempt += 1

    async def post_multipart(self, request: MultipartUploadRequest) -> HttpResponse:
        attempt = 0
        while True:
            if self._rate_limiter is not None:
                await self._rate_limiter.acquire()
            response = await self._inner.post_multipart(request)
            if (
                attempt >= self._policy.max_retries
                or not request.is_replayable
                or not is_rate_limited(response)
            ):
                return response
            delay = compute_retry_delay(
                self._policy, attempt, response.retry_after, self._random_fn
            )
            await self._sleeper(delay)  # type: ignore[misc]
            attempt += 1

    async def aclose(self) -> None:
        await self._inner.aclose()
