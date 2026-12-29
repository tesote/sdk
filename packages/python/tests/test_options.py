"""Every option of every method reaches the wire under its name."""

from __future__ import annotations

import inspect
import json
from typing import Any, Callable, Dict, List, Tuple
from urllib.parse import parse_qsl, urlsplit

import pytest

from tesote_sdk._operations import OPERATIONS
from tesote_sdk.errors import ConfigError
from tesote_sdk.transport import Transport
from tesote_sdk.v1.accounts import AccountsResource as V1Accounts
from tesote_sdk.v1.transactions import TransactionsResource as V1Transactions
from tesote_sdk.v2.accounts import AccountsResource
from tesote_sdk.v2.sync_sessions import SyncSessionsResource
from tesote_sdk.v2.transactions import TransactionsResource

from ._helpers import make_transport
from .conftest import ok_response

ANY_ANSWER: Dict[str, Any] = {
    **{key: [] for key in ("accounts", "transactions", "sessions", "results")},
    **{key: [] for key in ("added", "modified", "removed")},
    "pagination": {"has_more": False, "total_count": 0, "total_pages": 0},
    "sync_session_id": "s1",
    "has_more": False,
}
NUMBERS = {"page", "per_page", "limit", "offset", "count"}
# Second names of page and per_page, and what the methods refuse.
OTHER_NAMES = ["limit", "offset", "include_running_balance"]
# The list has every filter; a search and an export take them as keywords, without these.
LIST = inspect.signature(TransactionsResource.list_for_account).parameters
FILTERS = set(LIST) - {"self", "account_id", "cache_ttl"}
CURSORS = {"scope", "transactions_after_id", "transactions_before_id"}


def _options(names: Any) -> Dict[str, Any]:
    """Each option with its own name as the value, and a number for those that are one."""
    return {name: 7 if name in NUMBERS else name for name in names}


def _call(method: Callable[..., Any], skip: List[str], *ids: str, **more: Any) -> Any:
    """Call ``method`` with everything its signature has, so that a new option is sent too."""
    names = [
        name
        for name, parameter in inspect.signature(method).parameters.items()
        if parameter.kind is parameter.KEYWORD_ONLY and name not in [*skip, "cache_ttl"]
    ]
    return method(*ids, **{**_options(names), **more})


def _search(t: Transport) -> Any:
    filters = _options(FILTERS - CURSORS - {"q"})
    return TransactionsResource(t).search("q", account_id="tesote_account_id", filters=filters)


def _export(t: Transport) -> Any:
    filters = _options(FILTERS - CURSORS - {"page", "per_page"})
    return TransactionsResource(t).export("a1", format="format", bom=True, **filters)


CALLS: Dict[str, Callable[[Transport], Any]] = {
    "GET /v1/accounts": lambda t: _call(V1Accounts(t).list, []),
    "GET /v1/accounts/{account_id}/transactions": lambda t: _call(
        V1Transactions(t).list_for_account, [], "a1"
    ),
    "GET /v2/accounts": lambda t: _call(AccountsResource(t).list, []),
    "POST /v2/accounts/{account_id}/sync": lambda t: _call(AccountsResource(t).sync, [], "a1"),
    "GET /v2/accounts/{account_id}/transactions": lambda t: _call(
        TransactionsResource(t).list_for_account, [], "a1"
    ),
    "GET /v2/accounts/{account_id}/transactions/export": _export,
    "POST /v2/accounts/{account_id}/transactions/sync": lambda t: _call(
        TransactionsResource(t).sync, OTHER_NAMES, "a1"
    ),
    "GET /v2/accounts/{account_id}/sync_sessions": lambda t: _call(
        SyncSessionsResource(t).list, [], "a1"
    ),
    "POST /v2/transactions/sync": lambda t: _call(
        TransactionsResource(t).sync_legacy, OTHER_NAMES, account_id="tesote_account_id"
    ),
    "POST /v2/transactions/bulk": lambda t: TransactionsResource(t).bulk(
        ["a1"], **_options({"page", "per_page", "start_date", "end_date", "idempotency_key"})
    ),
    "GET /v2/transactions/search": _search,
}


def _wire(call: Dict[str, Any]) -> Tuple[Dict[str, Any], str]:
    if call["method"] == "GET":
        return dict(parse_qsl(urlsplit(call["url"]).query)), "idempotency_key"
    return json.loads(call["body"]), call["headers"]["Idempotency-key"]


@pytest.mark.parametrize("operation", [o for o, names in OPERATIONS.items() if names or o in CALLS])
def test_every_option_is_sent_under_its_name(operation: str) -> None:
    transport, opener = make_transport([ok_response(ANY_ANSWER)])
    CALLS[operation](transport)
    wire, idempotency_key = _wire(opener.calls[0])
    assert sorted(wire) == sorted(OPERATIONS[operation])
    for name, value in wire.items():
        assert value in (name, 7, "7", "true", ["a1"])
    assert idempotency_key == "idempotency_key"


def test_bulk_has_no_other_option() -> None:
    names = set(inspect.signature(TransactionsResource.bulk).parameters)
    sent = {"page", "per_page", "start_date", "end_date", "idempotency_key"}
    assert names == {"self", "account_ids", "limit", "offset", *sent}


def test_search_refuses_one_name_with_two_values() -> None:
    transport, opener = make_transport([ok_response(ANY_ANSWER)])
    transactions = TransactionsResource(transport)
    for filters in ({"q": "b"}, {"account_id": "a2"}, {"tesote_account_id": "a2"}, {"limit": 5}):
        with pytest.raises(ConfigError):
            transactions.search("a", account_id="a1", limit=10, filters=filters)
    transactions.search("a", account_id="a1", filters={"q": "a", "account_id": None})
    assert dict(parse_qsl(urlsplit(opener.calls[0]["url"]).query)) == {
        "q": "a",
        "tesote_account_id": "a1",
    }
