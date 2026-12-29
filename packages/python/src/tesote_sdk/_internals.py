"""Transport helper types: Response, RetryPolicy, CacheBackend, etc.

Split out so ``transport.py`` stays focused on the request loop.
"""

from __future__ import annotations

import math
import random
import sys
import time
from collections import OrderedDict
from typing import (
    Any,
    Callable,
    Dict,
    List,
    Mapping,
    Optional,
    Protocol,
    Sequence,
    Tuple,
    Union,
    runtime_checkable,
)

from .errors import ConfigError

JsonType = Union[Dict[str, Any], List[Any], str, int, float, bool, None]
LoggerCallback = Callable[[Mapping[str, Any]], None]


class Response:
    """Parsed transport response."""

    __slots__ = ("status", "headers", "body", "json", "request_id")

    def __init__(
        self,
        status: int,
        headers: Mapping[str, str],
        body: str,
        parsed: JsonType,
        request_id: Optional[str],
    ) -> None:
        self.status = status
        self.headers = headers
        self.body = body
        self.json = parsed
        self.request_id = request_id


CacheEntry = Tuple[float, Response]


@runtime_checkable
class CacheBackend(Protocol):
    """Pluggable response-cache contract.

    Default implementation is :class:`InMemoryLRUCache`. Users can drop in
    Redis, memcached, etc. by implementing ``get`` / ``set``.
    """

    def get(self, key: str) -> Optional[CacheEntry]:
        ...

    def set(self, key: str, value: CacheEntry) -> None:
        ...


class InMemoryLRUCache:
    """Bounded LRU with per-entry TTL stored alongside the value."""

    def __init__(self, max_entries: int = 256) -> None:
        self._max = max_entries
        self._store: OrderedDict[str, CacheEntry] = OrderedDict()

    def get(self, key: str) -> Optional[CacheEntry]:
        value = self._store.get(key)
        if value is None:
            return None
        expires_at, _response = value
        if expires_at <= time.monotonic():
            # why: drop stale entries on access; cheaper than a sweep thread
            self._store.pop(key, None)
            return None
        self._store.move_to_end(key)
        return value

    def set(self, key: str, value: CacheEntry) -> None:
        self._store[key] = value
        self._store.move_to_end(key)
        while len(self._store) > self._max:
            self._store.popitem(last=False)


class _NoAttemptError(ConfigError, ValueError):
    """A ``ValueError`` too: that is what earlier versions raise."""


class RetryPolicy:
    """Configurable retry policy. Defaults match docs/architecture/transport.md."""

    def __init__(
        self,
        max_attempts: int = 3,
        base_delay: float = 0.25,
        max_delay: float = 8.0,
    ) -> None:
        if max_attempts < 1:
            raise _NoAttemptError("max_attempts must be 1 or more", error_code="INVALID_ARGUMENT")
        self.max_attempts = max_attempts
        self.base_delay = base_delay
        self.max_delay = max_delay

    def compute_delay(self, attempt: int, retry_after: Optional[float] = None) -> float:
        """Seconds until the next attempt. ``max_delay`` bounds the backoff only."""
        if retry_after is not None and retry_after > 0:
            return retry_after
        capped = min(self.max_delay, self.base_delay * (2 ** attempt))
        # why: full jitter [0, capped] -- spreads retries when many clients fail together
        return random.uniform(0.0, capped)


class RateLimitSnapshot:
    """Read view of the most-recent rate-limit headers."""

    __slots__ = ("limit", "remaining", "reset")

    def __init__(
        self,
        limit: Optional[int],
        remaining: Optional[int],
        reset: Optional[int],
    ) -> None:
        self.limit = limit
        self.remaining = remaining
        self.reset = reset


def missing_key(answer: JsonType, keys: Sequence[str]) -> Optional[str]:
    """The first of ``keys`` that the answer does not have; see ``Transport.request``."""
    return next((key for key in keys if not _has_key(answer, key.split("."))), None)


def _has_key(answer: Any, path: List[str]) -> bool:
    if not isinstance(answer, dict):
        return False
    key, rest = path[0], path[1:]
    value = answer.get(key.rstrip("[]{}#"))
    if key.endswith("[]"):
        return isinstance(value, list) and all(
            isinstance(entry, dict) and (not rest or _has_key(entry, rest)) for entry in value
        )
    if key.endswith("{}"):
        return isinstance(value, dict)
    if key.endswith("#"):
        return isinstance(value, (int, float)) and value is not True and value >= 1
    return _has_key(value, rest) if rest else value is not None


def parse_seconds(value: Any) -> Optional[float]:
    """A number of seconds; ``None`` for what is no such number."""
    try:
        seconds = float(value)
    except (TypeError, ValueError):
        return None
    if math.isnan(seconds) or seconds < 0:
        return None
    return min(seconds, float(sys.maxsize))


def redact_bearer(api_key: str) -> str:
    if len(api_key) <= 4:
        return "Bearer ****"
    return "Bearer " + ("*" * (len(api_key) - 4)) + api_key[-4:]


__all__ = [
    "JsonType",
    "LoggerCallback",
    "Response",
    "CacheEntry",
    "CacheBackend",
    "InMemoryLRUCache",
    "RetryPolicy",
    "RateLimitSnapshot",
    "missing_key",
    "parse_seconds",
    "redact_bearer",
]
