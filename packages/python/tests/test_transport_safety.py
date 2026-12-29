"""What the transport sends again, what it caches, and which answers it refuses."""

from __future__ import annotations

import http.client
import socket
from typing import Any, List

import pytest

import tesote_sdk as sdk
from tesote_sdk.transport import InMemoryLRUCache, RetryPolicy, Transport

from ._helpers import make_transport
from .conftest import FakeHTTPResponse, ScriptedOpener, http_error, ok_response

JSON = {"Content-Type": "application/json"}


class BrokenBody(FakeHTTPResponse):
    """The headers arrive, the body does not."""

    def __init__(self, failure: Exception) -> None:
        super().__init__(200, JSON, b"")
        self._failure = failure

    def read(self) -> bytes:
        raise self._failure


@pytest.mark.parametrize("status", [502, 503, 504])
def test_post_is_sent_once_when_the_server_fails(status: int) -> None:
    transport, opener = make_transport([http_error(status, {}, {}), ok_response({})])
    with pytest.raises(sdk.ApiError):
        transport.request("POST", "/v2/accounts/a1/sync", body={}, idempotency_key="mine")
    assert len(opener.calls) == 1


@pytest.mark.parametrize(
    "failure", [socket.timeout("read"), ConnectionResetError("reset")], ids=["timeout", "reset"]
)
def test_post_is_sent_once_when_no_answer_comes(failure: Exception) -> None:
    transport, opener = make_transport([failure, ok_response({})])
    with pytest.raises(sdk.TransportError):
        transport.request("POST", "/v2/accounts/a1/sync", body={}, idempotency_key="mine")
    assert len(opener.calls) == 1


@pytest.mark.parametrize(("method", "sent"), [("HEAD", 2), ("PROPPATCH", 1), ("OPTIONS", 1)])
def test_only_a_read_is_sent_again_unasked(method: str, sent: int) -> None:
    transport, opener = make_transport([http_error(503, {}, {}), ok_response({})])
    if sent == 1:
        with pytest.raises(sdk.ServiceUnavailableError):
            transport.request(method, "/v2/accounts")
    else:
        transport.request(method, "/v2/accounts")
    assert len(opener.calls) == sent


def test_only_a_read_is_cached() -> None:
    opener = ScriptedOpener([ok_response({"n": 1}), ok_response({"n": 2})])
    transport = Transport("k", opener=opener, cache_backend=InMemoryLRUCache())
    for n in (1, 2):
        answer = transport.request("POST", "/v2/transactions/bulk", body={"n": n}, cache_ttl=60)
        assert answer.json == {"n": n}


def test_post_marked_retry_safe_is_sent_again() -> None:
    transport, opener = make_transport(
        [http_error(503, {}, {}), ConnectionResetError("reset"), ok_response({"ok": True})]
    )
    transport.request("POST", "/v2/transactions/bulk", body={}, retry_safe=True)
    assert len(opener.calls) == 3


def test_post_is_sent_again_after_429_which_refuses_it_before_acting() -> None:
    limited = http_error(429, {}, {"error_code": "RATE_LIMIT_EXCEEDED", "retry_after": 0})
    transport, opener = make_transport([limited, ok_response({"ok": True})])
    transport.request("POST", "/v2/accounts/a1/sync", body={})
    assert len(opener.calls) == 2


def test_query_timeout_is_not_repeated() -> None:
    slow = http_error(503, {}, {"error_code": "QUERY_TIMEOUT", "error": "narrow the range"})
    transport, opener = make_transport([slow, ok_response({})])
    with pytest.raises(sdk.ServiceUnavailableError) as exc:
        transport.request("GET", "/v2/transactions/search")
    assert type(exc.value).__name__ == "QueryTimeoutError"
    assert len(opener.calls) == 1


def test_sync_rate_limit_is_not_repeated() -> None:
    limited = http_error(429, {}, {"error_code": "SYNC_RATE_LIMIT_EXCEEDED", "retry_after": 3600})
    transport, opener = make_transport([limited, ok_response({})])
    with pytest.raises(sdk.SyncRateLimitExceededError) as exc:
        transport.request("POST", "/v2/accounts/a1/sync", body={})
    assert exc.value.retry_after == 3600
    assert len(opener.calls) == 1


@pytest.mark.parametrize(
    ("failure", "error"),
    [
        (socket.timeout("read"), sdk.TimeoutError),
        (http.client.IncompleteRead(b'{"acc'), sdk.NetworkError),
        (ConnectionResetError("reset"), sdk.NetworkError),
    ],
    ids=["timeout", "cut short", "reset"],
)
def test_a_body_that_does_not_arrive_raises_a_typed_error(
    failure: Exception, error: type
) -> None:
    transport, opener = make_transport([BrokenBody(failure)] * 3)
    with pytest.raises(error):
        transport.request("GET", "/v2/accounts")
    assert len(opener.calls) == 3


def test_a_success_body_that_is_not_its_json_raises_and_is_not_cached() -> None:
    opener = ScriptedOpener(
        [ok_response(b'{"accounts":[', headers=JSON), ok_response({"accounts": []}, headers=JSON)]
    )
    transport = Transport("sk_test", opener=opener, cache_backend=InMemoryLRUCache())
    with pytest.raises(sdk.TransportError) as exc:
        transport.request("GET", "/v2/accounts", cache_ttl=60)
    assert exc.value.error_code == "INVALID_RESPONSE"
    assert transport.request("GET", "/v2/accounts", cache_ttl=60).json == {"accounts": []}


class RecordingCache(InMemoryLRUCache):
    def __init__(self) -> None:
        super().__init__()
        self.keys: List[str] = []

    def set(self, key: str, value: Any) -> None:
        self.keys.append(key)
        super().set(key, value)


def test_cache_is_separate_per_api_key_and_per_base_url() -> None:
    shared = RecordingCache()
    opener = ScriptedOpener([ok_response({"owner": n}) for n in ("first", "second", "third")])

    def read(api_key: str, base_url: str = "https://api.example.test") -> Any:
        transport = Transport(
            api_key,
            base_url=base_url,
            opener=opener,
            cache_backend=shared,
            retry_policy=RetryPolicy(max_attempts=1),
        )
        body = transport.request("GET", "/v2/accounts", cache_ttl=60).json
        assert isinstance(body, dict)
        return body["owner"]

    assert read("sk_test_first_same-tail") == "first"
    assert read("sk_test_second_same-tail") == "second"
    assert read("sk_test_first_same-tail", "https://other.example.test") == "third"
    assert read("sk_test_first_same-tail") == "first"
    assert len(opener.calls) == 3
    assert not any("same-tail" in key for key in shared.keys)
