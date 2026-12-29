"""What version 0.2.0 took, the SDK still takes."""

from __future__ import annotations

import pytest

import tesote_sdk as sdk
from tesote_sdk import models
from tesote_sdk.transport import RetryPolicy

from ._helpers import make_transport
from .conftest import http_error


@pytest.mark.parametrize("code", ["FORBIDDEN_ACCOUNT_SCOPE", "FORBIDDEN_ACTION_SCOPE"])
def test_a_refused_scope_is_still_caught_as_before(code: str) -> None:
    transport, _ = make_transport([http_error(403, {}, {"error_code": code})])
    with pytest.raises(sdk.WorkspaceSuspendedError) as exc:
        transport.request("GET", "/v2/accounts")
    assert type(exc.value) is not sdk.WorkspaceSuspendedError


@pytest.mark.parametrize("error", [sdk.ConfigError, ValueError])
@pytest.mark.parametrize("attempts", [0, -1])
def test_a_retry_policy_without_an_attempt_is_refused(error: type, attempts: int) -> None:
    with pytest.raises(error):
        RetryPolicy(max_attempts=attempts)


def test_search_result_takes_a_total_without_pagination() -> None:
    result = models.SearchResult.from_dict({"transactions": [{"id": "t1"}], "total": 4})
    assert (len(result.transactions), result.total, result.pagination) == (1, 4, None)


def test_bulk_result_takes_bulk_results() -> None:
    account = {"account_id": "a1", "transactions": [], "pagination": {"has_more": True}}
    result = models.BulkResult.from_dict({"bulk_results": [account, {"account_id": "a2"}]})
    first, second = result.bulk_results
    assert first.pagination is not None and first.pagination.has_more
    assert (second.account_id, second.pagination) == ("a2", None)


def test_session_list_takes_its_page_from_the_data() -> None:
    page = models.SyncSessionList.from_dict(
        {"sync_sessions": [{"id": "s1"}], "limit": 1, "offset": 3, "has_more": False}
    )
    assert [session.id for session in page.sync_sessions] == ["s1"]
    assert (page.limit, page.offset, page.has_more) == (1, 3, False)
    empty = models.SyncSessionList.from_dict({})
    assert (empty.limit, empty.offset, empty.has_more) == (None, None, False)
