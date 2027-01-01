"""Shared fixture helpers for offline contract tests."""

from __future__ import annotations

import json
from pathlib import Path
from typing import Any

import httpx

FIXTURES_DIR = Path(__file__).resolve().parents[3] / "spec" / "fixtures"
TEST_API_KEY = "sk_test_super_secret_key_987654"


def load_fixture_text(name: str) -> str:
    return (FIXTURES_DIR / name).read_text(encoding="utf-8")


def load_fixture_json(name: str) -> dict[str, Any]:
    return json.loads(load_fixture_text(name))


def load_manifest() -> dict[str, Any]:
    return load_fixture_json("manifest.json")


def json_response(
    fixture_name: str,
    *,
    status_code: int = 200,
    headers: dict[str, str] | None = None,
) -> httpx.Response:
    return httpx.Response(
        status_code=status_code,
        headers={"content-type": "application/json", **(headers or {})},
        content=load_fixture_text(fixture_name).encode("utf-8"),
    )


def raw_json_response(
    payload: dict[str, Any],
    *,
    status_code: int = 200,
    headers: dict[str, str] | None = None,
) -> httpx.Response:
    return httpx.Response(
        status_code=status_code,
        headers={"content-type": "application/json", **(headers or {})},
        content=json.dumps(payload).encode("utf-8"),
    )


def text_response(
    body: str,
    *,
    status_code: int = 200,
    content_type: str = "text/html; charset=utf-8",
    headers: dict[str, str] | None = None,
) -> httpx.Response:
    return httpx.Response(
        status_code=status_code,
        headers={"content-type": content_type, **(headers or {})},
        content=body.encode("utf-8"),
    )
