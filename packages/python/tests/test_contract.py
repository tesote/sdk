"""Request and answer shapes of the API, as spec/v1.openapi.yaml and spec/v2.openapi.yaml have."""

from __future__ import annotations

import json
from typing import Any, Callable, Dict, List, Optional
from urllib.parse import parse_qsl, urlsplit

import pytest

import tesote_sdk as sdk
from tesote_sdk.transport import Transport
from tesote_sdk.v1.accounts import AccountsResource as V1Accounts
from tesote_sdk.v1.transactions import TransactionsResource as V1Transactions
from tesote_sdk.v2.accounts import AccountsResource
from tesote_sdk.v2.batches import BatchesResource
from tesote_sdk.v2.payment_methods import PaymentMethodsResource
from tesote_sdk.v2.sync_sessions import SyncSessionsResource
from tesote_sdk.v2.transaction_orders import TransactionOrdersResource
from tesote_sdk.v2.transactions import TransactionsResource

from ._helpers import make_transport
from .conftest import http_error, ok_response

EMPTY_SYNC = {
    "added": [],
    "modified": [],
    "removed": [],
    "next_cursor": None,
    "has_more": False,
    "cursor_used": "c0",
    "cursor_resolved_from": "stored",
}


def _transaction(tid: str) -> Dict[str, Any]:
    return {
        "id": tid,
        "status": "posted",
        "data": {"amount_cents": 100, "currency": "VES", "description_2": "branch 7"},
        "transaction_categories": [],
        "counterparty": {"name": "Acme", "external_identifier": "c-1", "email": "a@example.test"},
    }


def _query(call: Dict[str, Any]) -> Dict[str, str]:
    return dict(parse_qsl(urlsplit(call["url"]).query))


def _body(call: Dict[str, Any]) -> Any:
    return json.loads(call["body"])


# search ----------------------------------------------------------------------


def _search_answer() -> Any:
    return ok_response(
        {
            "transactions": [_transaction("t1")],
            "pagination": {
                "page": 3,
                "per_page": 25,
                "total_pages": 9,
                "total_count": 10000,
                "total_capped": True,
            },
        }
    )


def test_search_sends_the_names_the_api_reads() -> None:
    transport, opener = make_transport([_search_answer()])
    TransactionsResource(transport).search("coffee", account_id="a1", limit=25, offset=50)
    assert _query(opener.calls[0]) == {
        "q": "coffee",
        "tesote_account_id": "a1",
        "per_page": "25",
        "page": "3",
    }


def test_search_needs_no_q_when_another_filter_is_there() -> None:
    transport, opener = make_transport([_search_answer()])
    TransactionsResource(transport).search(filters={"external_service_id": "R1", "page": 2})
    assert _query(opener.calls[0]) == {"external_service_id": "R1", "page": "2"}


def test_search_returns_the_pagination_and_the_capped_total() -> None:
    transport, _ = make_transport([_search_answer()])
    result = TransactionsResource(transport).search("coffee")
    assert result.total == 10000
    assert result.pagination is not None
    assert result.pagination.total_pages == 9
    assert result.pagination.total_capped is True
    found = result.transactions[0]
    assert found.data.description_2 == "branch 7"
    assert found.counterparty is not None
    assert found.counterparty.external_identifier == "c-1"
    assert found.counterparty.email == "a@example.test"


@pytest.mark.parametrize(
    "arguments",
    [
        {"limit": 20, "offset": 30},
        {"limit": 251},
        {"limit": 0},
        {"limit": 20, "filters": {"page": 2}},
        {"account_id": "a1", "filters": {"tesote_account_id": "a2"}},
        {"filters": {"transactions_after_id": "t1"}},
        {"filters": {"scope": "all"}},
    ],
)
def test_search_raises_before_sending_what_the_api_would_ignore(arguments: Dict[str, Any]) -> None:
    transport, opener = make_transport([_search_answer()])
    with pytest.raises(sdk.ConfigError) as exc:
        TransactionsResource(transport).search("coffee", **arguments)
    assert exc.value.error_code == "INVALID_ARGUMENT"
    assert opener.calls == []


# bulk ------------------------------------------------------------------------


def _bulk_answer(rows: int, per_page: int) -> Any:
    return ok_response(
        {
            "results": [
                {
                    "account_id": "a1",
                    "total": rows,
                    "transactions": [_transaction(f"t{i}") for i in range(rows)],
                    "pagination": {
                        "current_page": 1,
                        "per_page": per_page,
                        "total_pages": 6,
                        "total_count": 12,
                    },
                }
            ]
        }
    )


@pytest.mark.parametrize(("rows", "has_more"), [(2, True), (1, False)])
def test_bulk_reads_results(rows: int, has_more: bool) -> None:
    transport, _ = make_transport([_bulk_answer(rows, 2)])
    result = TransactionsResource(transport).bulk(["a1"], per_page=2).bulk_results[0]
    assert (result.account_id, result.total, len(result.transactions)) == ("a1", rows, rows)
    assert result.pagination is not None
    assert result.pagination.has_more is has_more
    assert result.pagination.total_pages == 6
    assert result.pagination.current_page == 1


def test_bulk_sends_limit_and_offset_as_a_page_and_takes_dates() -> None:
    transport, opener = make_transport([_bulk_answer(0, 10)])
    TransactionsResource(transport).bulk(["a1"], limit=10, offset=10, start_date="2026-01-01")
    assert _body(opener.calls[0]) == {
        "account_ids": ["a1"],
        "page": 2,
        "per_page": 10,
        "start_date": "2026-01-01",
    }


def test_bulk_only_reads_so_it_is_sent_again() -> None:
    transport, opener = make_transport([http_error(503, {}, {}), _bulk_answer(0, 10)])
    TransactionsResource(transport).bulk(["a1"])
    assert len(opener.calls) == 2


def test_an_answer_without_its_key_raises() -> None:
    calls: List[Callable[[Transport], Any]] = [
        lambda t: TransactionsResource(t).bulk(["a1"]),
        lambda t: TransactionsResource(t).get("t1"),
        lambda t: TransactionsResource(t).list_for_account("a1"),
        lambda t: AccountsResource(t).get("a1"),
        lambda t: AccountsResource(t).list(),
        lambda t: SyncSessionsResource(t).list("a1"),
    ]
    for call in calls:
        transport, _ = make_transport([ok_response({"id": "a1", "something": []})])
        with pytest.raises(sdk.TransportError) as exc:
            call(transport)
        assert exc.value.error_code == "INVALID_RESPONSE"


# sync ------------------------------------------------------------------------


@pytest.mark.parametrize("cursor", [None, "", "now"])
def test_sync_that_moves_the_stored_cursor_is_sent_once(cursor: Optional[str]) -> None:
    transport, opener = make_transport([http_error(503, {}, {}), ok_response(EMPTY_SYNC)])
    with pytest.raises(sdk.ServiceUnavailableError):
        TransactionsResource(transport).sync("a1", cursor=cursor)
    assert len(opener.calls) == 1


def test_sync_with_its_own_cursor_is_sent_again() -> None:
    transport, opener = make_transport([http_error(503, {}, {}), ok_response(EMPTY_SYNC)])
    delta = TransactionsResource(transport).sync("a1", cursor="c0")
    assert len(opener.calls) == 2
    assert (delta.cursor_used, delta.cursor_resolved_from) == ("c0", "stored")


def test_sync_keeps_every_field_of_a_movement() -> None:
    movement = {
        "transaction_id": "t1",
        "description_2": "branch 7",
        "intercompany_transfer": {"id": "i1", "status": "paired", "direction": "outgoing"},
    }
    transport, _ = make_transport([ok_response({**EMPTY_SYNC, "added": [movement]})])
    added = TransactionsResource(transport).sync("a1", cursor="c0").added[0]
    assert added.description_2 == "branch 7"
    assert added.intercompany_transfer is not None
    assert added.intercompany_transfer.direction == "outgoing"


def test_sync_legacy_sends_the_account_as_tesote_account_id() -> None:
    transport, opener = make_transport([ok_response(EMPTY_SYNC)])
    TransactionsResource(transport).sync_legacy(account_id="a1", count=10)
    assert _body(opener.calls[0]) == {"tesote_account_id": "a1", "count": 10}


def test_sync_raises_on_what_the_api_would_ignore() -> None:
    transport, opener = make_transport([])
    resource = TransactionsResource(transport)
    with pytest.raises(sdk.ConfigError):
        resource.sync_legacy(count=10)
    with pytest.raises(sdk.ConfigError):
        resource.sync("a1", include_running_balance=True)
    assert opener.calls == []


def test_account_sync_returns_the_balance_sync() -> None:
    answer = {"sync_session_id": "s1", "balance_sync": {"status": "started"}}
    transport, _ = make_transport([ok_response(answer, status=202)])
    started = AccountsResource(transport).sync("a1")
    assert started.balance_sync is not None
    assert started.balance_sync.status == "started"


# export ----------------------------------------------------------------------


@pytest.mark.parametrize("name", ["page", "per_page", "scope", "transactions_after_id"])
def test_export_raises_on_what_the_api_would_ignore(name: str) -> None:
    transport, opener = make_transport([ok_response(b"csv")])
    with pytest.raises(sdk.ConfigError, match=name):
        TransactionsResource(transport).export("a1", **{name: "1"})
    assert opener.calls == []


# single records --------------------------------------------------------------


def test_single_records_are_read_from_their_envelope() -> None:
    account = {"account": {"id": "a1", "name": "Main"}}
    transaction = {"transaction": _transaction("t1")}
    transport, _ = make_transport([ok_response(b) for b in (account, transaction) * 2])
    assert V1Accounts(transport).get("a1").name == "Main"
    assert V1Transactions(transport).get("t1").id == "t1"
    assert AccountsResource(transport).get("a1").name == "Main"
    assert TransactionsResource(transport).get("t1").id == "t1"


def test_ids_are_escaped_in_the_path() -> None:
    transport, opener = make_transport([ok_response({"account": {"id": "a1"}})])
    AccountsResource(transport).get("a/1?x")
    assert opener.calls[0]["url"].endswith("/v2/accounts/a%2F1%3Fx")
    with pytest.raises(sdk.ConfigError):
        AccountsResource(transport).get("")


# lists -----------------------------------------------------------------------


def test_iter_goes_backwards_when_only_transactions_before_id_is_given() -> None:
    def page(ids: List[str], more: bool) -> Any:
        return ok_response(
            {
                "total": 3,
                "total_capped": True,
                "transactions": [_transaction(i) for i in ids],
                "pagination": {"has_more": more, "after_id": ids[0], "before_id": ids[-1]},
            }
        )

    transport, opener = make_transport([page(["t4", "t3"], True), page(["t2"], False)])
    resource = TransactionsResource(transport)
    found = list(resource.iter_for_account("a1", transactions_before_id="t5"))
    assert [t.id for t in found] == ["t4", "t3", "t2"]
    assert _query(opener.calls[1]) == {"transactions_before_id": "t3"}


def test_list_has_the_capped_flag_and_the_external_service_id_filter() -> None:
    pagination = {"has_more": False}
    answer = {"total": 10000, "total_capped": True, "transactions": [], "pagination": pagination}
    transport, opener = make_transport([ok_response(answer)])
    resource = TransactionsResource(transport)
    assert resource.list_for_account("a1", external_service_id="R1").total_capped is True
    assert _query(opener.calls[0]) == {"external_service_id": "R1"}


def _sessions(count: int) -> Any:
    session = {"id": "s", "status": "completed", "started_at": "2026-04-28T12:00:00Z"}
    return ok_response({"total": count, "sessions": [session] * count})


def test_sync_sessions_list_reads_sessions() -> None:
    transport, _ = make_transport([_sessions(2)])
    page = SyncSessionsResource(transport).list("a1", limit=2, offset=4)
    assert len(page.sync_sessions) == 2
    assert (page.total, page.limit, page.offset, page.has_more) == (2, 2, 4, True)


@pytest.mark.parametrize(
    ("page_size", "pages", "offsets"),
    [(2, [2, 2, 1], ["0", "2", "4"]), (500, [100, 1], ["0", "100"])],
)
def test_sync_sessions_iter_goes_on_until_a_page_is_not_full(
    page_size: int, pages: List[int], offsets: List[str]
) -> None:
    transport, opener = make_transport([_sessions(n) for n in pages])
    found = list(SyncSessionsResource(transport).iter("a1", page_size=page_size))
    assert len(found) == sum(pages)
    assert [_query(c)["offset"] for c in opener.calls] == offsets


def test_sync_session_scores_are_numbers() -> None:
    scores = {"total_duration": 90, "complexity_score": "1.5", "sync_speed_score": None}
    transport, _ = make_transport([ok_response({"id": "s1", "performance": scores})])
    performance = SyncSessionsResource(transport).get("a1", "s1").performance
    assert performance is not None
    assert (performance.complexity_score, performance.sync_speed_score) == (1.5, None)


# endpoints the API no longer has ---------------------------------------------


def test_removed_endpoints_raise_without_a_request() -> None:
    transport, opener = make_transport([])
    orders = TransactionOrdersResource(transport)
    batches = BatchesResource(transport)
    methods = PaymentMethodsResource(transport)
    calls: List[Callable[[], Any]] = [
        lambda: orders.list("a1", status="draft"),
        lambda: list(orders.iter("a1")),
        lambda: orders.get("a1", "o1"),
        lambda: orders.create("a1", amount="1", currency="VES", description="x"),
        lambda: orders.submit("a1", "o1", token="1"),
        lambda: orders.cancel("a1", "o1"),
        lambda: batches.create("a1", [{"amount": "1"}]),
        lambda: batches.get("a1", "b1"),
        lambda: batches.approve("a1", "b1"),
        lambda: batches.submit("a1", "b1"),
        lambda: batches.cancel("a1", "b1"),
        lambda: methods.list(currency="USD"),
        lambda: list(methods.iter()),
        lambda: methods.get("p1"),
        lambda: methods.create(method_type="wire", currency="USD", details={}),
        lambda: methods.update("p1", label="x"),
        lambda: methods.delete("p1"),
    ]
    for call in calls:
        with pytest.raises(sdk.EndpointRemovedError) as exc:
            call()
        assert exc.value.error_code == "ENDPOINT_REMOVED"
    assert opener.calls == []
