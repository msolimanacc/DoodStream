"""Immutable configuration, retry policy, and shared URL validation helpers."""

from __future__ import annotations

import math
from typing import Any
from urllib.parse import urlparse

from pydantic import BaseModel, ConfigDict, Field, model_validator

from .errors import REDACTED_MARKER, AuthenticationError, ValidationError
from .ports import AsyncRateLimiter, RateLimiter

DEFAULT_BASE_URL = "https://doodapi.co/api"
DEFAULT_EMBED_BASE_URL = "https://dood.so"
DEFAULT_TIMEOUT_SECONDS = 30.0
DEFAULT_UPLOAD_TIMEOUT_SECONDS = 600.0
DEFAULT_MAX_RETRIES = 3
DEFAULT_BASE_DELAY_SECONDS = 0.5
DEFAULT_MAX_DELAY_SECONDS = 30.0
DEFAULT_JITTER_FACTOR = 0.25


def normalize_http_base_url(url: str, param_name: str) -> str:
    """Validates an absolute HTTP(S) URL and strips trailing slashes."""
    if not isinstance(url, str) or not url.strip():
        raise ValidationError(f"{param_name} must be a valid absolute HTTP or HTTPS URL.")
    trimmed = url.strip()
    parsed = urlparse(trimmed)
    if parsed.scheme not in ("http", "https") or not parsed.netloc:
        raise ValidationError(f"{param_name} must be a valid absolute HTTP or HTTPS URL.")
    return trimmed.rstrip("/")


def _require_positive_finite(value: Any, name: str) -> float:
    if isinstance(value, bool) or not isinstance(value, (int, float)):
        raise ValidationError(f"{name} must be a positive finite number.")
    fval = float(value)
    if not math.isfinite(fval) or fval <= 0:
        raise ValidationError(f"{name} must be a positive finite number.")
    return fval


def _require_non_negative_finite(value: Any, name: str) -> float:
    if isinstance(value, bool) or not isinstance(value, (int, float)):
        raise ValidationError(f"{name} must be a non-negative finite number.")
    fval = float(value)
    if not math.isfinite(fval) or fval < 0:
        raise ValidationError(f"{name} must be a non-negative finite number.")
    return fval


class RetryPolicy(BaseModel):
    """Exponential backoff + jitter retry policy configuration."""

    model_config = ConfigDict(frozen=True)

    max_retries: int = DEFAULT_MAX_RETRIES
    base_delay: float = DEFAULT_BASE_DELAY_SECONDS
    max_delay: float = DEFAULT_MAX_DELAY_SECONDS
    jitter_factor: float = DEFAULT_JITTER_FACTOR

    @model_validator(mode="before")
    @classmethod
    def _validate_fields(cls, data: Any) -> Any:
        if not isinstance(data, dict):
            return data
        if "max_retries" in data:
            mr = data["max_retries"]
            if isinstance(mr, bool) or not isinstance(mr, int) or mr < 0:
                raise ValidationError("retry_policy.max_retries must be a non-negative integer.")
        if "base_delay" in data:
            _require_non_negative_finite(data["base_delay"], "retry_policy.base_delay")
        if "max_delay" in data:
            _require_non_negative_finite(data["max_delay"], "retry_policy.max_delay")
        if "jitter_factor" in data:
            jf = _require_non_negative_finite(data["jitter_factor"], "retry_policy.jitter_factor")
            if jf > 1.0:
                raise ValidationError("retry_policy.jitter_factor must be between 0 and 1.")
        return data


class DoodStreamConfig(BaseModel):
    """Immutable SDK configuration with API-key redaction in `__repr__` and `__str__`."""

    model_config = ConfigDict(frozen=True, arbitrary_types_allowed=True)

    api_key: str = Field(repr=False)
    base_url: str = DEFAULT_BASE_URL
    embed_base_url: str = DEFAULT_EMBED_BASE_URL
    timeout: float = DEFAULT_TIMEOUT_SECONDS
    upload_timeout: float = DEFAULT_UPLOAD_TIMEOUT_SECONDS
    retry_policy: RetryPolicy = Field(default_factory=RetryPolicy)
    user_agent: str | None = None
    rate_limiter: RateLimiter | None = Field(default=None, repr=False)
    async_rate_limiter: AsyncRateLimiter | None = Field(default=None, repr=False)

    @model_validator(mode="before")
    @classmethod
    def _validate_fields(cls, data: Any) -> Any:
        if not isinstance(data, dict):
            return data
        raw_key = data.get("api_key")
        if not isinstance(raw_key, str) or not raw_key.strip():
            raise AuthenticationError("api_key is required and cannot be empty or whitespace.")

        updated = dict(data)
        updated["base_url"] = normalize_http_base_url(
            data.get("base_url", DEFAULT_BASE_URL), "base_url"
        )
        updated["embed_base_url"] = normalize_http_base_url(
            data.get("embed_base_url", DEFAULT_EMBED_BASE_URL), "embed_base_url"
        )
        if "timeout" in data:
            updated["timeout"] = _require_positive_finite(data["timeout"], "timeout")
        if "upload_timeout" in data:
            updated["upload_timeout"] = _require_positive_finite(
                data["upload_timeout"], "upload_timeout"
            )
        return updated

    def __repr__(self) -> str:
        return (
            f"DoodStreamConfig(base_url={self.base_url!r}, "
            f"embed_base_url={self.embed_base_url!r}, "
            f"timeout={self.timeout!r}, "
            f"upload_timeout={self.upload_timeout!r}, "
            f"api_key={REDACTED_MARKER!r})"
        )

    def __str__(self) -> str:
        return self.__repr__()
