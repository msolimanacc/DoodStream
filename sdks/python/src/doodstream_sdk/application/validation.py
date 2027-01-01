"""Pure boundary validators shared across sync and async services."""

from __future__ import annotations

import re
from collections.abc import Sequence
from datetime import date, datetime
from urllib.parse import urlparse

from ..domain.errors import ValidationError

_ISO_DATE_PATTERN = re.compile(r"^\d{4}-\d{2}-\d{2}$")
_TIMESTAMP_PATTERN = re.compile(r"^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}$")


def require_non_empty(value: str | None, param_name: str) -> str:
    if not isinstance(value, str) or not value.strip():
        raise ValidationError(f"{param_name} is required and cannot be empty or whitespace.")
    return value.strip()


def require_http_url(url: str | None, param_name: str) -> str:
    trimmed = require_non_empty(url, param_name)
    parsed = urlparse(trimmed)
    if parsed.scheme not in ("http", "https") or not parsed.netloc:
        raise ValidationError(f"{param_name} must be a valid absolute HTTP or HTTPS URL.")
    return trimmed


def validate_date_param(value: str | date | None, param_name: str) -> str | None:
    if value is None:
        return None
    if isinstance(value, date):
        return value.strftime("%Y-%m-%d")
    if not isinstance(value, str) or not _ISO_DATE_PATTERN.match(value.strip()):
        raise ValidationError(f"{param_name} must be in YYYY-MM-DD format.")
    trimmed = value.strip()
    try:
        date.fromisoformat(trimmed)
    except ValueError:
        raise ValidationError(f"{param_name} must be a valid calendar date (YYYY-MM-DD).") from None
    return trimmed


def validate_int_range(
    value: int | None,
    param_name: str,
    *,
    min_value: int | None = None,
    max_value: int | None = None,
) -> int | None:
    if value is None:
        return None
    if isinstance(value, bool) or not isinstance(value, int):
        raise ValidationError(f"{param_name} must be an integer.")
    if min_value is not None and value < min_value:
        raise ValidationError(f"{param_name} must be >= {min_value}.")
    if max_value is not None and value > max_value:
        raise ValidationError(f"{param_name} must be <= {max_value}.")
    return value


def validate_created_param(created: str | int | None) -> str | None:
    if created is None:
        return None
    if isinstance(created, bool):
        raise ValidationError("created must be a timestamp string or a non-negative integer.")
    if isinstance(created, int):
        if created < 0:
            raise ValidationError("created minutes-ago value must be a non-negative integer.")
        return str(created)
    if isinstance(created, str):
        trimmed = created.strip()
        if not trimmed:
            raise ValidationError("created timestamp cannot be empty or whitespace.")
        if not _TIMESTAMP_PATTERN.match(trimmed):
            raise ValidationError("created timestamp must be in YYYY-MM-DD HH:MM:SS format.")
        try:
            datetime.strptime(trimmed, "%Y-%m-%d %H:%M:%S")
        except ValueError:
            raise ValidationError(
                "created timestamp must be a valid calendar date and time (YYYY-MM-DD HH:MM:SS)."
            ) from None
        return trimmed
    raise ValidationError("created must be a timestamp string or a non-negative integer.")


def join_file_codes(file_codes: str | Sequence[str], param_name: str = "file_codes") -> str:
    if isinstance(file_codes, str):
        return require_non_empty(file_codes, param_name)
    if not isinstance(file_codes, Sequence) or len(file_codes) == 0:
        raise ValidationError(f"{param_name} must contain at least one non-empty file code.")
    cleaned = [require_non_empty(code, param_name) for code in file_codes]
    return ",".join(cleaned)
