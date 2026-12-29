"""v2 transaction_orders resource. The API no longer has these endpoints: every method raises."""

from __future__ import annotations

from typing import Any, Iterator, Mapping, Optional

from ..models import TransactionOrder, TransactionOrderList
from ..transport import Transport
from ._removed import endpoint_removed


class TransactionOrdersResource:
    """`/v2/accounts/{id}/transaction_orders`: the API no longer has it, every method raises."""

    def __init__(self, transport: Transport) -> None:
        self._transport = transport

    def list(
        self,
        account_id: str,
        *,
        limit: Optional[int] = None,
        offset: Optional[int] = None,
        status: Optional[str] = None,
        created_after: Optional[str] = None,
        created_before: Optional[str] = None,
        batch_id: Optional[str] = None,
        cache_ttl: Optional[float] = None,
    ) -> TransactionOrderList:
        raise endpoint_removed("transaction_orders.list")

    def iter(
        self,
        account_id: str,
        *,
        status: Optional[str] = None,
        batch_id: Optional[str] = None,
        page_size: int = 50,
    ) -> Iterator[TransactionOrder]:
        raise endpoint_removed("transaction_orders.iter")

    def get(
        self,
        account_id: str,
        order_id: str,
        *,
        cache_ttl: Optional[float] = None,
    ) -> TransactionOrder:
        raise endpoint_removed("transaction_orders.get")

    def create(
        self,
        account_id: str,
        *,
        amount: str,
        currency: str,
        description: str,
        destination_payment_method_id: Optional[str] = None,
        beneficiary: Optional[Mapping[str, Any]] = None,
        scheduled_for: Optional[str] = None,
        metadata: Optional[Mapping[str, Any]] = None,
        idempotency_key: Optional[str] = None,
    ) -> TransactionOrder:
        raise endpoint_removed("transaction_orders.create")

    def submit(
        self,
        account_id: str,
        order_id: str,
        *,
        token: Optional[str] = None,
        idempotency_key: Optional[str] = None,
    ) -> TransactionOrder:
        raise endpoint_removed("transaction_orders.submit")

    def cancel(
        self,
        account_id: str,
        order_id: str,
        *,
        idempotency_key: Optional[str] = None,
    ) -> TransactionOrder:
        raise endpoint_removed("transaction_orders.cancel")


__all__ = ["TransactionOrdersResource"]
