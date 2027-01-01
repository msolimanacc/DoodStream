"""Pure, zero-network embed extras URL builders shared by sync and async clients."""

from __future__ import annotations

import re
from collections.abc import Sequence
from urllib.parse import quote, urlparse

from ..domain.config import DEFAULT_EMBED_BASE_URL, normalize_http_base_url
from ..domain.errors import ValidationError
from ..domain.models import EmbedUrlOptions, SubtitleTrack
from .validation import require_http_url, require_non_empty

_WHITESPACE_PATTERN = re.compile(r"\s")


def _extract_file_code(file_code_or_embed_path: str) -> str:
    raw = require_non_empty(file_code_or_embed_path, "file_code_or_embed_path")
    candidate = f"https:{raw}" if raw.startswith("//") else raw

    parsed = urlparse(candidate)
    if parsed.scheme:
        if parsed.scheme not in ("http", "https") or not parsed.netloc:
            raise ValidationError(
                "Could not extract a valid file code from file_code_or_embed_path."
            )
        path_part = parsed.path
        is_absolute_http = True
    else:
        path_part = re.split(r"[?#]", candidate, maxsplit=1)[0]
        is_absolute_http = False

    raw_path = path_part.strip()
    normalized = raw_path.lstrip("/")
    if normalized.lower().startswith("e/"):
        normalized = normalized[2:]
    elif (raw_path.startswith("/") or is_absolute_http) and normalized.lower() == "e":
        raise ValidationError("Could not extract a valid file code from file_code_or_embed_path.")
    normalized = normalized.rstrip("/")

    if not normalized or "/" in normalized or _WHITESPACE_PATTERN.search(normalized):
        raise ValidationError("Could not extract a valid file code from file_code_or_embed_path.")
    return normalized


def _build_subtitles_query(subtitles: Sequence[SubtitleTrack]) -> str:
    if not isinstance(subtitles, Sequence) or isinstance(subtitles, (str, bytes)):
        raise ValidationError("subtitles must be a non-empty sequence of SubtitleTrack items.")
    if len(subtitles) == 0:
        raise ValidationError("At least one subtitle track is required.")

    parts: list[str] = []
    for idx, track in enumerate(subtitles, start=1):
        if not isinstance(track, SubtitleTrack):
            raise ValidationError(f"subtitles[{idx - 1}] must be a SubtitleTrack instance.")
        file_url = require_http_url(track.file_url, f"subtitles[{idx - 1}].file_url")
        label = require_non_empty(track.label, f"subtitles[{idx - 1}].label")
        parts.append(f"c{idx}_file={quote(file_url, safe='')}")
        parts.append(f"c{idx}_label={quote(label, safe='')}")
    return "&".join(parts)


class ExtrasService:
    """Zero-network URL builders for DoodStream embed posters and remote subtitles."""

    def __init__(self, embed_base_url: str = DEFAULT_EMBED_BASE_URL) -> None:
        self._embed_base_url = normalize_http_base_url(embed_base_url, "embed_base_url")

    def build_remote_splash_url(
        self,
        file_code_or_embed_path: str,
        poster_url: str,
    ) -> str:
        code = _extract_file_code(file_code_or_embed_path)
        valid_poster = require_http_url(poster_url, "poster_url")
        return f"{self._embed_base_url}/e/{quote(code, safe='')}?c_poster={quote(valid_poster, safe='')}"

    def build_remote_subtitles_url(
        self,
        file_code_or_embed_path: str,
        subtitles: Sequence[SubtitleTrack],
    ) -> str:
        code = _extract_file_code(file_code_or_embed_path)
        query = _build_subtitles_query(subtitles)
        return f"{self._embed_base_url}/e/{quote(code, safe='')}?{query}"

    def build_remote_subtitle_json_url(
        self,
        file_code_or_embed_path: str,
        subtitle_json_url: str,
    ) -> str:
        code = _extract_file_code(file_code_or_embed_path)
        valid_json_url = require_http_url(subtitle_json_url, "subtitle_json_url")
        return (
            f"{self._embed_base_url}/e/{quote(code, safe='')}"
            f"?subtitle_json={quote(valid_json_url, safe='')}"
        )

    def build_embed_url(
        self,
        file_code_or_embed_path: str,
        options: EmbedUrlOptions | None = None,
        *,
        poster_url: str | None = None,
        subtitles: Sequence[SubtitleTrack] | None = None,
        subtitle_json_url: str | None = None,
    ) -> str:
        code = _extract_file_code(file_code_or_embed_path)
        resolved = options or EmbedUrlOptions(
            poster_url=poster_url,
            subtitles=subtitles,
            subtitle_json_url=subtitle_json_url,
        )
        if resolved.subtitles is not None and resolved.subtitle_json_url is not None:
            raise ValidationError(
                "subtitles and subtitle_json_url cannot both be specified at the same time."
            )

        parts: list[str] = []
        if resolved.poster_url is not None:
            valid_poster = require_http_url(resolved.poster_url, "poster_url")
            parts.append(f"c_poster={quote(valid_poster, safe='')}")
        if resolved.subtitles is not None:
            parts.append(_build_subtitles_query(resolved.subtitles))
        elif resolved.subtitle_json_url is not None:
            valid_json = require_http_url(resolved.subtitle_json_url, "subtitle_json_url")
            parts.append(f"subtitle_json={quote(valid_json, safe='')}")

        base_embed = f"{self._embed_base_url}/e/{quote(code, safe='')}"
        return base_embed if not parts else f"{base_embed}?{'&'.join(parts)}"
