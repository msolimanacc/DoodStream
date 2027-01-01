"""API-key redaction and safe response snippet helpers."""

from __future__ import annotations

import re
from urllib.parse import quote

from ..domain.errors import REDACTED_MARKER, redact_api_key_patterns

_WHITESPACE_PATTERN = re.compile(r"\s+")


def redact_api_key(text: str | None, api_key: str | None = None) -> str:
    """Redacts the exact API key (raw and URL-encoded) plus known secret patterns."""
    if not text:
        return ""

    result = text
    if api_key:
        result = result.replace(api_key, REDACTED_MARKER)
        encoded = quote(api_key, safe="")
        if encoded != api_key:
            result = result.replace(encoded, REDACTED_MARKER)

    return redact_api_key_patterns(result)


def create_redacted_snippet(
    body: str | None,
    api_key: str | None = None,
    max_length: int = 256,
) -> str:
    """Normalizes whitespace, redacts secrets, and truncates body snippets for errors."""
    if not body or not body.strip():
        return ""

    normalized = _WHITESPACE_PATTERN.sub(" ", body).strip()
    redacted = redact_api_key(normalized, api_key)
    if len(redacted) <= max_length:
        return redacted
    return f"{redacted[:max_length]}..."


__all__ = ["REDACTED_MARKER", "create_redacted_snippet", "redact_api_key"]
