"""v2 payment_methods resource. The API no longer has these endpoints: every method raises."""

from __future__ import annotations

from typing import Any, Iterator, Mapping, Optional

from ..models import PaymentMethod, PaymentMethodList
from ..transport import Transport
from ._removed import endpoint_removed


class PaymentMethodsResource:
    """`/v2/payment_methods`: the API no longer has it, every method raises."""

    def __init__(self, transport: Transport) -> None:
        self._transport = transport

    def list(
        self,
        *,
        limit: Optional[int] = None,
        offset: Optional[int] = None,
        method_type: Optional[str] = None,
        currency: Optional[str] = None,
        counterparty_id: Optional[str] = None,
        verified: Optional[bool] = None,
        cache_ttl: Optional[float] = None,
    ) -> PaymentMethodList:
        raise endpoint_removed("payment_methods.list")

    def iter(
        self,
        *,
        method_type: Optional[str] = None,
        currency: Optional[str] = None,
        counterparty_id: Optional[str] = None,
        verified: Optional[bool] = None,
        page_size: int = 50,
    ) -> Iterator[PaymentMethod]:
        raise endpoint_removed("payment_methods.iter")

    def get(
        self,
        payment_method_id: str,
        *,
        cache_ttl: Optional[float] = None,
    ) -> PaymentMethod:
        raise endpoint_removed("payment_methods.get")

    def create(
        self,
        *,
        method_type: str,
        currency: str,
        details: Mapping[str, Any],
        label: Optional[str] = None,
        counterparty_id: Optional[str] = None,
        counterparty: Optional[Mapping[str, Any]] = None,
        idempotency_key: Optional[str] = None,
    ) -> PaymentMethod:
        raise endpoint_removed("payment_methods.create")

    def update(
        self,
        payment_method_id: str,
        *,
        method_type: Optional[str] = None,
        currency: Optional[str] = None,
        label: Optional[str] = None,
        details: Optional[Mapping[str, Any]] = None,
        counterparty_id: Optional[str] = None,
        counterparty: Optional[Mapping[str, Any]] = None,
        idempotency_key: Optional[str] = None,
    ) -> PaymentMethod:
        raise endpoint_removed("payment_methods.update")

    def delete(
        self,
        payment_method_id: str,
        *,
        idempotency_key: Optional[str] = None,
    ) -> None:
        raise endpoint_removed("payment_methods.delete")


__all__ = ["PaymentMethodsResource"]
