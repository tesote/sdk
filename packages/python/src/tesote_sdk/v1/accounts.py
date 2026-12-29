"""v1 accounts resource. Read-only on `/v1/accounts`."""

from __future__ import annotations

from typing import Optional

from .._operations import call
from ..models import Account, AccountList
from ..transport import Transport


class AccountsResource:
    """Read-only accounts on `/v1/accounts`."""

    def __init__(self, transport: Transport) -> None:
        self._transport = transport

    def list(
        self,
        *,
        page: Optional[int] = None,
        per_page: Optional[int] = None,
        include: Optional[str] = None,
        sort: Optional[str] = None,
        cache_ttl: Optional[float] = None,
    ) -> AccountList:
        """GET /v1/accounts -- page-based pagination, ETag-cached for 60s upstream."""
        body = call(
            self._transport,
            "GET /v1/accounts",
            expects="accounts",
            params={
                "page": page,
                "per_page": per_page,
                "include": include,
                "sort": sort,
            },
            cache_ttl=cache_ttl,
        )
        return AccountList.from_dict(body)

    def get(self, account_id: str, *, cache_ttl: Optional[float] = None) -> Account:
        """GET /v1/accounts/{id}."""
        body = call(
            self._transport,
            "GET /v1/accounts/{account_id}",
            account_id,
            expects="account",
            cache_ttl=cache_ttl,
        )
        return Account.from_dict(body["account"])


__all__ = ["AccountsResource"]
