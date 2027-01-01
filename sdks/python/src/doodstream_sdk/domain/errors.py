"""Typed exception hierarchy and pattern-based API-key scrubbing."""

from __future__ import annotations

import re

REDACTED_MARKER = "[REDACTED]"

_QUERY_PARAM_PATTERN = re.compile(
    r"([?&;,\s](?:api_key|key)\s*=\s*)([^&#\s;\"',}]+)",
    re.IGNORECASE,
)
_START_PARAM_PATTERN = re.compile(
    r"(^(?:api_key|key)\s*=\s*)([^&#\s;\"',}]+)",
    re.IGNORECASE,
)
_JSON_FIELD_PATTERN = re.compile(
    r"([\"'](?:api_key|key)[\"']\s*:\s*[\"'])([^\"']+)([\"'])",
    re.IGNORECASE,
)
_BARE_HTTP_QUERY_PATTERN = re.compile(
    r"(https?://[^\s\"'?#]+\?)([^=&#\s\"']+)(?=$|[&#\s\"'])",
    re.IGNORECASE,
)
_BARE_UPLOAD_QUERY_PATTERN = re.compile(
    r"(/upload/[^\s\"'?#]*\?)([^=&#\s\"']+)(?=$|[&#\s\"'])",
    re.IGNORECASE,
)


def redact_api_key_patterns(text: str) -> str:
    """Scrubs `key=`, `api_key=`, JSON secret fields, and bare `?{api_key}` upload URLs."""
    result = _QUERY_PARAM_PATTERN.sub(rf"\g<1>{REDACTED_MARKER}", text)
    result = _START_PARAM_PATTERN.sub(rf"\g<1>{REDACTED_MARKER}", result)
    result = _JSON_FIELD_PATTERN.sub(rf"\g<1>{REDACTED_MARKER}\g<3>", result)
    result = _BARE_HTTP_QUERY_PATTERN.sub(rf"\g<1>{REDACTED_MARKER}", result)
    result = _BARE_UPLOAD_QUERY_PATTERN.sub(rf"\g<1>{REDACTED_MARKER}", result)
    return result


class DoodStreamError(Exception):
    """Base error for all failures raised by `doodstream-sdk`.

    Error messages and metadata are automatically scrubbed for API keys.
    """

    def __init__(
        self,
        message: str,
        *,
        status: int | None = None,
        api_message: str | None = None,
        server_time: str | None = None,
    ) -> None:
        super().__init__(redact_api_key_patterns(message))
        self.status = status
        self.api_message = (
            redact_api_key_patterns(api_message) if api_message is not None else None
        )
        self.server_time = server_time


class ValidationError(DoodStreamError):
    """Raised when caller inputs fail boundary validation before any network request."""

    def __init__(self, message: str) -> None:
        super().__init__(message)


class AuthenticationError(DoodStreamError):
    """Raised when the API key is missing, blank, or rejected with 401/403."""

    def __init__(
        self,
        message: str,
        *,
        status: int | None = None,
        api_message: str | None = None,
        server_time: str | None = None,
    ) -> None:
        super().__init__(
            message,
            status=status,
            api_message=api_message,
            server_time=server_time,
        )


class RateLimitError(DoodStreamError):
    """Raised when DoodStream responds with HTTP or envelope status 429."""

    def __init__(
        self,
        message: str,
        *,
        status: int = 429,
        api_message: str | None = None,
        server_time: str | None = None,
        retry_after: float | None = None,
    ) -> None:
        super().__init__(
            message,
            status=status,
            api_message=api_message,
            server_time=server_time,
        )
        self.retry_after = retry_after


class NotFoundError(DoodStreamError):
    """Raised when DoodStream responds with HTTP or envelope status 404."""

    def __init__(
        self,
        message: str,
        *,
        status: int = 404,
        api_message: str | None = None,
        server_time: str | None = None,
    ) -> None:
        super().__init__(
            message,
            status=status,
            api_message=api_message,
            server_time=server_time,
        )


class ApiError(DoodStreamError):
    """Raised for non-200 HTTP/envelope responses or non-JSON CDN error payloads."""

    def __init__(
        self,
        message: str,
        *,
        status: int,
        api_message: str | None = None,
        server_time: str | None = None,
        body_snippet: str | None = None,
    ) -> None:
        super().__init__(
            message,
            status=status,
            api_message=api_message,
            server_time=server_time,
        )
        self.status: int = status
        self.body_snippet = (
            redact_api_key_patterns(body_snippet) if body_snippet is not None else None
        )


class NetworkError(DoodStreamError):
    """Raised on timeouts, DNS/TLS issues, or transport-level failures."""

    def __init__(self, message: str, *, is_timeout: bool = False) -> None:
        super().__init__(message)
        self.is_timeout = is_timeout
