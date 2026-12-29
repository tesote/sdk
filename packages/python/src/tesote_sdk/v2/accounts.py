"""v2 accounts resource: list, get, sync."""

from __future__ import annotations

from typing import Optional

from .._operations import call
from ..models import Account, AccountList, AccountSyncStarted
from ..transport import Transport


class AccountsResource:
    """`/v2/accounts` -- list, get, sync."""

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
        body = call(
            self._transport,
            "GET /v2/accounts",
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
        body = call(
            self._transport,
            "GET /v2/accounts/{account_id}",
            account_id,
            expects="account",
            cache_ttl=cache_ttl,
        )
        return Account.from_dict(body["account"])

    def sync(
        self,
        account_id: str,
        *,
        idempotency_key: Optional[str] = None,
    ) -> AccountSyncStarted:
        """POST /v2/accounts/{id}/sync -- start a bank sync; read sync_sessions for the outcome.

        It opens a session at the bank, so it is not sent again when its answer is lost.
        """
        body = call(
            self._transport,
            "POST /v2/accounts/{account_id}/sync",
            account_id,
            expects="sync_session_id",
            idempotency_key=idempotency_key,
        )
        return AccountSyncStarted.from_dict(body)


__all__ = ["AccountsResource"]
