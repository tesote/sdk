"""Every iterator ends, or raises, and never asks for the same page twice."""

from __future__ import annotations

from typing import Any, Callable, Dict, List

import pytest

import tesote_sdk as sdk
from tesote_sdk.transport import Transport
from tesote_sdk.v1.transactions import TransactionsResource as V1Transactions
from tesote_sdk.v2.sync_sessions import SyncSessionsResource
from tesote_sdk.v2.transactions import TransactionsResource

from ._helpers import make_transport
from .conftest import ok_response

CURSOR_ITERATORS: Dict[str, Callable[[Transport], Any]] = {
    "v1": lambda t: V1Transactions(t).iter_for_account("a1"),
    "v2": lambda t: TransactionsResource(t).iter_for_account("a1"),
    "v2 backwards": lambda t: TransactionsResource(t).iter_for_account(
        "a1", transactions_before_id="t0"
    ),
}


def _page(cursor: Any, *ids: str) -> Any:
    pagination = {"has_more": True, "after_id": cursor, "before_id": cursor}
    return ok_response({"transactions": [{"id": i} for i in ids], "pagination": pagination})


@pytest.mark.parametrize("name", CURSOR_ITERATORS)
@pytest.mark.parametrize("cursors", [[None], [""], ["t1", "t1"], ["t1", "t2", "t1"]], ids=str)
def test_more_transactions_without_a_new_cursor_is_an_error(name: str, cursors: List[Any]) -> None:
    transport, opener = make_transport([_page(cursor, "t") for cursor in cursors])
    seen = []
    with pytest.raises(sdk.TransportError) as exc:
        for transaction in CURSOR_ITERATORS[name](transport):
            seen.append(transaction.id)
    assert exc.value.error_code == "INVALID_RESPONSE"
    assert len(seen) == len(opener.calls) == len(cursors)


def test_the_cursor_the_caller_started_from_is_not_asked_again() -> None:
    transport, opener = make_transport([_page("t0", "t")])
    walk = TransactionsResource(transport).iter_for_account("a1", transactions_after_id="t0")
    with pytest.raises(sdk.TransportError):
        list(walk)
    assert len(opener.calls) == 1


def test_sessions_end_with_an_empty_page() -> None:
    full = ok_response({"sessions": [{"id": "s1"}, {"id": "s2"}]})
    transport, opener = make_transport([full, ok_response({"sessions": []})])
    walk = SyncSessionsResource(transport).iter("a1", page_size=2)
    assert [session.id for session in walk] == ["s1", "s2"]
    assert len(opener.calls) == 2


@pytest.mark.parametrize("size", [0, -1])
def test_a_page_size_below_one_is_refused(size: int) -> None:
    transport, opener = make_transport([])
    sessions, transactions = SyncSessionsResource(transport), TransactionsResource(transport)
    for call in (
        lambda: list(sessions.iter("a1", page_size=size)),
        lambda: sessions.list("a1", limit=size),
        lambda: transactions.list_for_account("a1", per_page=size),
        lambda: transactions.bulk(["a1"], per_page=size),
        lambda: transactions.search("x", limit=size),
        lambda: transactions.search("x", filters={"per_page": size}),
        lambda: sdk.V1Client("k").accounts.list(per_page=size),
    ):
        with pytest.raises(sdk.ConfigError, match="1"):
            call()
    assert opener.calls == []
