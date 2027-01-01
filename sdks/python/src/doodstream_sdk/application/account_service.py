"""Account API service (sync and async) sharing pure request building and parsing."""

from __future__ import annotations

from datetime import date

from ..domain.models import AccountInfo, AccountStat, DmcaItem
from ..domain.ports import AsyncHttpTransport, HttpTransport
from ..infrastructure.parsers import (
    parse_account_info,
    parse_account_stats,
    parse_dmca_list,
    parse_envelope,
)
from .validation import validate_date_param, validate_int_range


def _build_stats_query(
    last: int | None,
    from_date: str | date | None,
    to_date: str | date | None,
) -> dict[str, str | None]:
    validated_last = validate_int_range(last, "last", min_value=1)
    return {
        "last": str(validated_last) if validated_last is not None else None,
        "from_date": validate_date_param(from_date, "from_date"),
        "to_date": validate_date_param(to_date, "to_date"),
    }


def _build_dmca_query(
    per_page: int | None,
    page: int | None,
) -> dict[str, str | None]:
    validated_per_page = validate_int_range(per_page, "per_page", min_value=1)
    validated_page = validate_int_range(page, "page", min_value=1)
    return {
        "per_page": str(validated_per_page) if validated_per_page is not None else None,
        "page": str(validated_page) if validated_page is not None else None,
    }


class AccountService:
    """Synchronous DoodStream Account operations."""

    def __init__(self, transport: HttpTransport, api_key: str) -> None:
        self._transport = transport
        self._api_key = api_key

    def get_info(self) -> AccountInfo:
        response = self._transport.get("account/info", {}, is_idempotent=True)
        envelope, _ = parse_envelope(response, api_key=self._api_key)
        return parse_account_info(envelope)

    def get_stats(
        self,
        last: int | None = None,
        from_date: str | date | None = None,
        to_date: str | date | None = None,
    ) -> list[AccountStat]:
        query = _build_stats_query(last, from_date, to_date)
        response = self._transport.get("account/stats", query, is_idempotent=True)
        envelope, _ = parse_envelope(response, api_key=self._api_key)
        return parse_account_stats(envelope)

    def get_dmca_list(
        self,
        per_page: int | None = None,
        page: int | None = None,
    ) -> list[DmcaItem]:
        query = _build_dmca_query(per_page, page)
        response = self._transport.get("dmca/list", query, is_idempotent=True)
        envelope, _ = parse_envelope(response, api_key=self._api_key)
        return parse_dmca_list(envelope)


class AsyncAccountService:
    """Asynchronous DoodStream Account operations."""

    def __init__(self, transport: AsyncHttpTransport, api_key: str) -> None:
        self._transport = transport
        self._api_key = api_key

    async def get_info(self) -> AccountInfo:
        response = await self._transport.get("account/info", {}, is_idempotent=True)
        envelope, _ = parse_envelope(response, api_key=self._api_key)
        return parse_account_info(envelope)

    async def get_stats(
        self,
        last: int | None = None,
        from_date: str | date | None = None,
        to_date: str | date | None = None,
    ) -> list[AccountStat]:
        query = _build_stats_query(last, from_date, to_date)
        response = await self._transport.get("account/stats", query, is_idempotent=True)
        envelope, _ = parse_envelope(response, api_key=self._api_key)
        return parse_account_stats(envelope)

    async def get_dmca_list(
        self,
        per_page: int | None = None,
        page: int | None = None,
    ) -> list[DmcaItem]:
        query = _build_dmca_query(per_page, page)
        response = await self._transport.get("dmca/list", query, is_idempotent=True)
        envelope, _ = parse_envelope(response, api_key=self._api_key)
        return parse_dmca_list(envelope)
