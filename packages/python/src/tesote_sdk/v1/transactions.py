"""v1 transactions resource. Read-only.

Endpoints: `/v1/accounts/{id}/transactions`, `/v1/transactions/{id}`.
"""

from __future__ import annotations

from typing import Iterator, Optional

from .._operations import call
from .._pagination import follow_cursor
from ..models import Transaction, TransactionList
from ..transport import Transport


class TransactionsResource:
    """v1 transactions: list-for-account (cursor) + show-by-id."""

    def __init__(self, transport: Transport) -> None:
        self._transport = transport

    def list_for_account(
        self,
        account_id: str,
        *,
        start_date: Optional[str] = None,
        end_date: Optional[str] = None,
        scope: Optional[str] = None,
        page: Optional[int] = None,
        per_page: Optional[int] = None,
        transactions_after_id: Optional[str] = None,
        transactions_before_id: Optional[str] = None,
        cache_ttl: Optional[float] = None,
    ) -> TransactionList:
        """GET /v1/accounts/{id}/transactions."""
        body = call(
            self._transport,
            "GET /v1/accounts/{account_id}/transactions",
            account_id,
            expects="transactions",
            params={
                "start_date": start_date,
                "end_date": end_date,
                "scope": scope,
                "page": page,
                "per_page": per_page,
                "transactions_after_id": transactions_after_id,
                "transactions_before_id": transactions_before_id,
            },
            cache_ttl=cache_ttl,
        )
        return TransactionList.from_dict(body)

    def iter_for_account(
        self,
        account_id: str,
        *,
        start_date: Optional[str] = None,
        end_date: Optional[str] = None,
        scope: Optional[str] = None,
        per_page: Optional[int] = None,
    ) -> Iterator[Transaction]:
        """Iterate every transaction for the account, following the cursor."""

        def fetch(after_id: Optional[str], _before_id: Optional[str]) -> TransactionList:
            return self.list_for_account(
                account_id,
                start_date=start_date,
                end_date=end_date,
                scope=scope,
                per_page=per_page,
                transactions_after_id=after_id,
            )

        return follow_cursor(fetch)

    def get(self, transaction_id: str, *, cache_ttl: Optional[float] = None) -> Transaction:
        """GET /v1/transactions/{id}."""
        body = call(
            self._transport,
            "GET /v1/transactions/{transaction_id}",
            transaction_id,
            expects="transaction",
            cache_ttl=cache_ttl,
        )
        return Transaction.from_dict(body["transaction"])


__all__ = ["TransactionsResource"]
