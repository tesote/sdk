"""What a whole answer is, and that nothing less is returned or cached."""

from __future__ import annotations

import json
from typing import Any, Dict, List, Optional

import pytest

import tesote_sdk as sdk
from tesote_sdk import transport as transport_module
from tesote_sdk.transport import InMemoryLRUCache, Transport
from tesote_sdk.v1.accounts import AccountsResource as V1Accounts
from tesote_sdk.v1.transactions import TransactionsResource as V1Transactions
from tesote_sdk.v2.accounts import AccountsResource
from tesote_sdk.v2.transactions import TransactionsResource

from ._helpers import make_transport
from .conftest import ScriptedOpener, http_error, ok_response

ACCOUNTS: Dict[str, Any] = {"accounts": [], "pagination": {"total_pages": 1}}
LIST: Dict[str, Any] = {"transactions": [], "pagination": {"has_more": False}}
SYNC: Dict[str, Any] = {
    "added": [],
    "modified": [],
    "removed": [],
    "next_cursor": None,
    "has_more": False,
}

READS: Dict[str, Any] = {
    "v1 accounts": (ACCOUNTS, lambda t: V1Accounts(t).list()),
    "v1 list": (LIST, lambda t: V1Transactions(t).list_for_account("a1")),
    "v2 accounts": (ACCOUNTS, lambda t: AccountsResource(t).list()),
    "v2 list": (LIST, lambda t: TransactionsResource(t).list_for_account("a1")),
    "search": (LIST, lambda t: TransactionsResource(t).search("x")),
    "sync": (SYNC, lambda t: TransactionsResource(t).sync("a1", cursor="c0")),
    "older sync": (SYNC, lambda t: TransactionsResource(t).sync_legacy(account_id="a1")),
}


@pytest.mark.parametrize("name", READS)
def test_half_an_answer_is_an_error(name: str) -> None:
    whole, call = READS[name]
    call(make_transport([ok_response(whole)])[0])
    for key in set(whole) - {"next_cursor"}:
        without = {k: v for k, v in whole.items() if k != key}
        for half in (without, {**whole, key: None}):
            transport, _ = make_transport([ok_response(half)])
            with pytest.raises(sdk.TransportError, match=key) as exc:
                call(transport)
            assert exc.value.error_code == "INVALID_RESPONSE"


@pytest.mark.parametrize("key", ["account_id", "transactions", "pagination", "per_page"])
def test_bulk_needs_every_key_of_every_account(key: str) -> None:
    entries: List[Dict[str, Any]] = [
        {"account_id": a, "transactions": [], "pagination": {"per_page": 50}} for a in ("a0", "a1")
    ]
    del (entries[1]["pagination"] if key == "per_page" else entries[1])[key]
    transport, _ = make_transport([ok_response({"results": entries})])
    with pytest.raises(sdk.TransportError, match=key):
        TransactionsResource(transport).bulk(["a0", "a1"])


def test_only_a_whole_answer_is_cached() -> None:
    whole = {**ACCOUNTS, "accounts": [{"id": "a1"}]}
    opener = ScriptedOpener([ok_response({}), ok_response(whole)])
    accounts = AccountsResource(
        Transport("k", opener=opener, cache_backend=InMemoryLRUCache())
    )
    with pytest.raises(sdk.TransportError):
        accounts.list(cache_ttl=60)
    assert len(accounts.list(cache_ttl=60).accounts) == 1
    assert len(accounts.list(cache_ttl=60).accounts) == 1
    assert len(opener.calls) == 2


def test_an_entry_that_is_no_whole_answer_is_not_used() -> None:
    opener = ScriptedOpener([ok_response({}), ok_response(ACCOUNTS)])
    transport = Transport("k", opener=opener, cache_backend=InMemoryLRUCache())
    transport.request("GET", "/v2/accounts", cache_ttl=60)
    assert AccountsResource(transport).list(cache_ttl=60).accounts == []
    assert len(opener.calls) == 2


@pytest.mark.parametrize("params", [{"account_id": "a1"}, {"filters": {"status": "posted"}}])
def test_search_takes_one_filter_alone(params: Dict[str, Any]) -> None:
    transport, opener = make_transport([ok_response(LIST)])
    TransactionsResource(transport).search(**params)
    assert len(opener.calls) == 1


def test_cache_is_separate_per_credential_sent() -> None:
    logged: List[Any] = []

    def owner(request: Any, timeout: Optional[float] = None) -> Any:
        return ok_response({"owner": request.get_header("Authorization")})

    transport = Transport(
        "sk_own", opener=owner, cache_backend=InMemoryLRUCache(), logger=logged.append
    )
    for headers, want in (
        (None, "Bearer sk_own"),
        ({"Authorization": "Bearer sk_first"}, "Bearer sk_first"),
        ({"authorization": "Bearer sk_second"}, "Bearer sk_second"),
        ({"AUTHORIZATION": "Bearer sk_first"}, "Bearer sk_first"),
        (None, "Bearer sk_own"),
    ):
        response = transport.request("GET", "/v2/accounts", cache_ttl=60, extra_headers=headers)
        assert response.json == {"owner": want}
    assert "sk_second" not in json.dumps(logged)


@pytest.fixture
def waits(monkeypatch: pytest.MonkeyPatch) -> List[float]:
    waited: List[float] = []
    monkeypatch.setattr(transport_module, "_sleep", waited.append)
    return waited


def _limited(header: Optional[str], body: Any) -> Any:
    return http_error(429, {} if header is None else {"Retry-After": header}, body)


@pytest.mark.parametrize(
    ("header", "body"),
    [
        ("61", {}),
        ("99999999999999999999", {}),
        ("1e999", {}),
        (None, {"retry_after": 3600}),
        (None, b'{"retry_after": 1e999}'),
    ],
)
def test_a_long_retry_after_is_not_waited_for(
    header: Optional[str], body: Any, waits: List[float]
) -> None:
    transport, opener = make_transport([_limited(header, body), ok_response({})])
    with pytest.raises(sdk.RateLimitExceededError) as exc:
        transport.request("GET", "/v2/accounts")
    assert exc.value.retry_after is not None and exc.value.retry_after > 60
    assert len(opener.calls) == 1
    assert waits == []


@pytest.mark.parametrize(("header", "wait"), [("60", 60), ("1.5", 2)])
def test_up_to_a_minute_is_waited_for_in_full(header: str, wait: int, waits: List[float]) -> None:
    transport, opener = make_transport([_limited(header, {}), ok_response({})])
    transport.request("GET", "/v2/accounts")
    assert len(opener.calls) == 2
    assert waits == [wait]


def test_a_retry_after_that_is_no_number_is_left_out(waits: List[float]) -> None:
    transport, opener = make_transport([_limited("nan", {}), ok_response({})])
    transport.request("GET", "/v2/accounts")
    assert len(opener.calls) == 2


