"""v2 batches resource. The API no longer has these endpoints: every method raises."""

from __future__ import annotations

from typing import Any, Mapping, Optional, Sequence

from ..models import (
    BatchApproveResult,
    BatchCancelResult,
    BatchCreateResult,
    BatchSubmitResult,
    BatchSummary,
)
from ..transport import Transport
from ._removed import endpoint_removed


class BatchesResource:
    """`/v2/accounts/{id}/batches`: the API no longer has it, every method raises."""

    def __init__(self, transport: Transport) -> None:
        self._transport = transport

    def create(
        self,
        account_id: str,
        orders: Sequence[Mapping[str, Any]],
        *,
        idempotency_key: Optional[str] = None,
    ) -> BatchCreateResult:
        raise endpoint_removed("batches.create")

    def get(
        self,
        account_id: str,
        batch_id: str,
        *,
        cache_ttl: Optional[float] = None,
    ) -> BatchSummary:
        raise endpoint_removed("batches.get")

    def approve(
        self,
        account_id: str,
        batch_id: str,
        *,
        idempotency_key: Optional[str] = None,
    ) -> BatchApproveResult:
        raise endpoint_removed("batches.approve")

    def submit(
        self,
        account_id: str,
        batch_id: str,
        *,
        token: Optional[str] = None,
        idempotency_key: Optional[str] = None,
    ) -> BatchSubmitResult:
        raise endpoint_removed("batches.submit")

    def cancel(
        self,
        account_id: str,
        batch_id: str,
        *,
        idempotency_key: Optional[str] = None,
    ) -> BatchCancelResult:
        raise endpoint_removed("batches.cancel")


__all__ = ["BatchesResource"]
