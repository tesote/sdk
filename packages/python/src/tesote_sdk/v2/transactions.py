"""v2 transactions resource: per-account list, sync, search, bulk, export, get-by-id."""

from __future__ import annotations

from typing import Any, Dict, Iterator, List, Mapping, Optional

from .._operations import call, invalid_argument, send, to_page
from .._pagination import follow_cursor
from ..models import (
    BulkResult,
    SearchResult,
    SyncDelta,
    Transaction,
    TransactionList,
)
from ..transport import Transport

_SEARCH_MAX_PER_PAGE = 250
_BULK_MAX_PER_PAGE = 1000


class TransactionsResource:
    """v2 transactions: filtering on /v2/accounts/{id}/transactions, sync, search, bulk, export."""

    def __init__(self, transport: Transport) -> None:
        self._transport = transport

    # -- list / iter for account ----------------------------------------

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
        transaction_date_after: Optional[str] = None,
        transaction_date_before: Optional[str] = None,
        created_after: Optional[str] = None,
        updated_after: Optional[str] = None,
        amount_min: Optional[float] = None,
        amount_max: Optional[float] = None,
        amount: Optional[float] = None,
        status: Optional[str] = None,
        category_id: Optional[str] = None,
        counterparty_id: Optional[str] = None,
        q: Optional[str] = None,
        type: Optional[str] = None,  # noqa: A002 -- matches API param name
        reference_code: Optional[str] = None,
        external_service_id: Optional[str] = None,
        cache_ttl: Optional[float] = None,
    ) -> TransactionList:
        """GET /v2/accounts/{id}/transactions."""
        body = call(
            self._transport,
            "GET /v2/accounts/{account_id}/transactions",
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
                "transaction_date_after": transaction_date_after,
                "transaction_date_before": transaction_date_before,
                "created_after": created_after,
                "updated_after": updated_after,
                "amount_min": amount_min,
                "amount_max": amount_max,
                "amount": amount,
                "status": status,
                "category_id": category_id,
                "counterparty_id": counterparty_id,
                "q": q,
                "type": type,
                "reference_code": reference_code,
                "external_service_id": external_service_id,
            },
            cache_ttl=cache_ttl,
        )
        return TransactionList.from_dict(body)

    def iter_for_account(
        self,
        account_id: str,
        *,
        per_page: Optional[int] = None,
        transactions_after_id: Optional[str] = None,
        transactions_before_id: Optional[str] = None,
        **filters: Any,
    ) -> Iterator[Transaction]:
        """Iterate every transaction for the account, following the cursor.

        With only ``transactions_before_id`` it goes backwards from that transaction,
        newest first.
        """

        def fetch(after_id: Optional[str], before_id: Optional[str]) -> TransactionList:
            return self.list_for_account(
                account_id,
                per_page=per_page,
                transactions_after_id=after_id,
                transactions_before_id=before_id,
                **filters,
            )

        return follow_cursor(
            fetch, after_id=transactions_after_id, before_id=transactions_before_id
        )

    # -- export ---------------------------------------------------------

    def export(
        self,
        account_id: str,
        *,
        format: str = "csv",  # noqa: A002 -- matches API param
        start_date: Optional[str] = None,
        end_date: Optional[str] = None,
        **filters: Any,
    ) -> str:
        """GET /v2/accounts/{id}/transactions/export. Returns the file body as text.

        ``filters`` are those of :meth:`list_for_account`, and ``bom``. An export has no
        pages: ``scope``, ``page``, ``per_page`` and the cursors raise a ``ConfigError``.
        """
        response = send(
            self._transport,
            "GET /v2/accounts/{account_id}/transactions/export",
            account_id,
            params={"format": format, "start_date": start_date, "end_date": end_date, **filters},
        )
        return response.body

    # -- get by id ------------------------------------------------------

    def get(self, transaction_id: str, *, cache_ttl: Optional[float] = None) -> Transaction:
        """GET /v2/transactions/{id} -- v1 schema (not SyncTransaction)."""
        body = call(
            self._transport,
            "GET /v2/transactions/{transaction_id}",
            transaction_id,
            expects="transaction",
            cache_ttl=cache_ttl,
        )
        return Transaction.from_dict(body["transaction"])

    # -- sync (per-account + legacy) ------------------------------------

    def sync(
        self,
        account_id: str,
        *,
        count: Optional[int] = None,
        cursor: Optional[str] = None,
        include_running_balance: Optional[bool] = None,
        idempotency_key: Optional[str] = None,
    ) -> SyncDelta:
        """POST /v2/accounts/{id}/transactions/sync -- what changed since ``cursor``.

        ``cursor`` is the ``next_cursor`` of the page before. Without it, or with ``now``,
        the API goes on from the position it stored for this API key and moves it, so such
        a call is never sent twice. ``include_running_balance`` raises a ``ConfigError``: a
        setting of the workspace decides.
        """
        self._refuse_running_balance(include_running_balance)
        body = call(
            self._transport,
            "POST /v2/accounts/{account_id}/transactions/sync",
            account_id,
            expects="added",
            params={"count": count, "cursor": cursor},
            retry_safe=self._has_own_position(cursor),
            idempotency_key=idempotency_key,
        )
        return SyncDelta.from_dict(body)

    def sync_legacy(
        self,
        *,
        account_id: Optional[str] = None,
        count: Optional[int] = None,
        cursor: Optional[str] = None,
        include_running_balance: Optional[bool] = None,
        idempotency_key: Optional[str] = None,
    ) -> SyncDelta:
        """POST /v2/transactions/sync, the older route of :meth:`sync`.

        ``account_id`` is required.
        """
        if not account_id:
            raise invalid_argument("account_id is required")
        self._refuse_running_balance(include_running_balance)
        body = call(
            self._transport,
            "POST /v2/transactions/sync",
            expects="added",
            params={"tesote_account_id": account_id, "count": count, "cursor": cursor},
            retry_safe=self._has_own_position(cursor),
            idempotency_key=idempotency_key,
        )
        return SyncDelta.from_dict(body)

    @staticmethod
    def _has_own_position(cursor: Optional[str]) -> bool:
        return cursor is not None and cursor.strip() not in {"", "now"}

    @staticmethod
    def _refuse_running_balance(include_running_balance: Optional[bool]) -> None:
        if include_running_balance is not None:
            raise invalid_argument(
                "include_running_balance is not a parameter: a setting of the workspace decides"
            )

    # -- bulk -----------------------------------------------------------

    def bulk(
        self,
        account_ids: List[str],
        *,
        page: Optional[int] = None,
        per_page: Optional[int] = None,
        limit: Optional[int] = None,
        offset: Optional[int] = None,
        start_date: Optional[str] = None,
        end_date: Optional[str] = None,
        idempotency_key: Optional[str] = None,
    ) -> BulkResult:
        """POST /v2/transactions/bulk -- one page for each of up to 100 accounts.

        ``limit`` is another name for ``per_page`` (up to 1000). ``offset`` is sent as
        ``page``, so it must be a multiple of ``limit``.
        """
        params = {
            "account_ids": list(account_ids),
            "page": page,
            "per_page": per_page,
            "limit": limit,
            "offset": offset,
            "start_date": start_date,
            "end_date": end_date,
        }
        body = call(
            self._transport,
            "POST /v2/transactions/bulk",
            expects="results",
            params=to_page(params, _BULK_MAX_PER_PAGE),
            retry_safe=True,  # why: it only reads; POST carries the list of accounts
            idempotency_key=idempotency_key,
        )
        return BulkResult.from_dict(body)

    # -- search ---------------------------------------------------------

    def search(
        self,
        q: Optional[str] = None,
        *,
        account_id: Optional[str] = None,
        limit: Optional[int] = None,
        offset: Optional[int] = None,
        filters: Optional[Mapping[str, Any]] = None,
        cache_ttl: Optional[float] = None,
    ) -> SearchResult:
        """GET /v2/transactions/search -- across every account the API key can read.

        Needs ``q`` or one of the ``filters``: those of :meth:`list_for_account` but
        ``scope`` and the cursors, which a search does not have and which raise a
        ``ConfigError``. ``limit`` is another name for ``per_page`` (up to 250). ``offset``
        is sent as ``page``, so it must be a multiple of ``limit``.
        """
        params: Dict[str, Any] = {
            "q": q,
            "account_id": account_id,
            "limit": limit,
            "offset": offset,
            **(filters or {}),
        }
        account = params.pop("account_id")
        if account is not None and params.get("tesote_account_id") is not None:
            raise invalid_argument("give tesote_account_id or account_id, not both")
        if account is not None:
            params["tesote_account_id"] = account
        body = call(
            self._transport,
            "GET /v2/transactions/search",
            expects="pagination",
            params=to_page(params, _SEARCH_MAX_PER_PAGE),
            cache_ttl=cache_ttl,
        )
        return SearchResult.from_dict(body)


__all__ = ["TransactionsResource"]
