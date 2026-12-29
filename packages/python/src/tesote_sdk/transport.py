"""Single HTTP client for every resource module across v1/v2.

Owns: bearer injection, retries with exponential backoff + jitter, rate-limit
header capture, idempotency-key auto-generation, request-id propagation into
errors, opt-in TTL LRU cache separate per API key, bearer redaction in logs and
error summaries.

Stdlib only -- ``urllib.request`` + ``json``. Zero runtime dependencies.
"""

from __future__ import annotations

import hashlib
import http.client
import json
import math
import socket
import ssl
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid
from typing import Any, Callable, Dict, Mapping, Optional, Sequence

from ._internals import (
    CacheBackend,
    InMemoryLRUCache,
    JsonType,
    LoggerCallback,
    RateLimitSnapshot,
    Response,
    RetryPolicy,
    missing_key,
    parse_seconds,
    redact_bearer,
)
from ._version import __version__
from .errors import (
    ApiError,
    NetworkError,
    QueryTimeoutError,
    SyncRateLimitExceededError,
    TesoteError,
    TimeoutError,
    TlsError,
    TransportError,
    classify_api_error,
)

DEFAULT_BASE_URL = "https://equipo.tesote.com/api"
DEFAULT_CONNECT_TIMEOUT = 5.0
DEFAULT_READ_TIMEOUT = 30.0

# The methods that change nothing on the server; any other is taken to change something.
_READS = frozenset({"GET", "HEAD"})
_RETRY_STATUS = frozenset({429, 502, 503, 504})
# The longest wait, in seconds, that the API may ask for and the client sits out: a window of
# its rate limit. After a longer one the error is raised at once, with ``retry_after``.
_MAX_RETRY_AFTER = 60


def _sleep(seconds: float) -> None:  # why: indirection makes tests deterministic
    if seconds > 0:
        time.sleep(seconds)


# why: kept for back-compat with tests that import this private helper directly
_redact_bearer = redact_bearer


class Transport:
    """Single HTTP client used by every versioned resource module."""

    def __init__(
        self,
        api_key: str,
        *,
        base_url: str = DEFAULT_BASE_URL,
        connect_timeout: float = DEFAULT_CONNECT_TIMEOUT,
        read_timeout: float = DEFAULT_READ_TIMEOUT,
        retry_policy: Optional[RetryPolicy] = None,
        cache_backend: Optional[CacheBackend] = None,
        user_agent: Optional[str] = None,
        logger: Optional[LoggerCallback] = None,
        opener: Optional[Callable[..., Any]] = None,
    ) -> None:
        self._api_key = api_key
        self._base_url = base_url.rstrip("/")
        self._connect_timeout = connect_timeout
        self._read_timeout = read_timeout
        self._retry_policy = retry_policy or RetryPolicy()
        self._cache_backend = cache_backend
        self._user_agent = user_agent or self._default_user_agent()
        self._logger = logger
        # why: caller-injected opener allows tests to swap urlopen without monkeypatching
        self._opener = opener or urllib.request.urlopen
        self.last_rate_limit: Optional[RateLimitSnapshot] = None

    @staticmethod
    def _default_user_agent() -> str:
        v = sys.version_info
        return f"tesote-sdk-py/{__version__} (python/{v.major}.{v.minor}.{v.micro})"

    @property
    def base_url(self) -> str:
        return self._base_url

    def request(
        self,
        method: str,
        path: str,
        *,
        query: Optional[Mapping[str, Any]] = None,
        body: Optional[Mapping[str, Any]] = None,
        idempotency_key: Optional[str] = None,
        cache_ttl: Optional[float] = None,
        extra_headers: Optional[Mapping[str, str]] = None,
        retry_safe: Optional[bool] = None,
        required_keys: Sequence[str] = (),
    ) -> Response:
        """Execute one logical request, including retries.

        Returns a parsed :class:`Response`. On a non-2xx that we do not retry
        (or retries exhausted), raises the typed :class:`ApiError` subclass.

        ``retry_safe`` says that sending the request twice changes nothing on the
        server. Only such a request is sent again after a timeout, a lost
        connection, 502, 503 or 504. Default: true for a read (GET, HEAD), false for
        the rest. ``idempotency_key`` is sent as a header, for tracing; the API does
        not deduplicate by it, so it does not make a request safe to repeat.

        ``cache_ttl`` works for a read only.

        ``extra_headers`` replace the headers of the same name that the SDK sets.

        ``required_keys`` are the keys the answer must have, and not as null. With them the
        body has to be JSON, whatever media type the answer names. An answer without one
        raises a :class:`TransportError` and is not cached. ``results[]`` is a list of
        objects, ``account{}`` an object, ``per_page#`` a number of 1 or more, and
        ``results[].account_id`` the key ``account_id`` of every entry of ``results``.
        """
        method_upper = method.upper()
        is_read = method_upper in _READS
        may_repeat = is_read if retry_safe is None else retry_safe
        full_url = self._build_url(path, query)
        headers = self._build_headers(method_upper, idempotency_key, extra_headers)

        cache_key: Optional[str] = None
        if cache_ttl and is_read:
            cache_key = self._cache_key(method_upper, full_url, headers)
        if cache_key and self._cache_backend is not None:
            cached = self._cache_backend.get(cache_key)
            # why: an entry stored by a call that required fewer keys is no answer to this one
            if cached is not None and missing_key(cached[1].json, required_keys) is None:
                return cached[1]

        encoded_body = json.dumps(body).encode("utf-8") if body is not None else None
        request_summary = self._summarize_request(method_upper, path, query, body)

        attempt = 0
        last_error: Optional[TesoteError] = None
        while attempt < self._retry_policy.max_attempts:
            attempt += 1
            try:
                response = self._perform(method_upper, full_url, headers, encoded_body)
            except TesoteError as exc:
                exc.attempts = attempt
                last_error = exc
                if not self._should_retry_error(exc, may_repeat):
                    raise
                _sleep(self._retry_policy.compute_delay(attempt))
                continue

            self._capture_rate_limit(response.headers)
            if 200 <= response.status < 300:
                self._require_whole_answer(response, required_keys, request_summary, attempt)
                if cache_key and self._cache_backend is not None and cache_ttl:
                    expires_at = time.monotonic() + cache_ttl
                    self._cache_backend.set(cache_key, (expires_at, response))
                return response

            wait = self._retry_after(response)
            api_error = self._build_api_error(
                response, wait, request_summary=request_summary, attempts=attempt
            )
            last_error = api_error
            if (
                self._should_retry_status(api_error, may_repeat)
                and attempt < self._retry_policy.max_attempts
            ):
                _sleep(self._retry_policy.compute_delay(attempt, wait))
                continue
            raise api_error

        # why: loop exited via `continue` only; surface the last typed error
        assert last_error is not None
        raise last_error

    # ------------------------------------------------------------------
    # internals
    # ------------------------------------------------------------------

    def _build_url(self, path: str, query: Optional[Mapping[str, Any]]) -> str:
        if not path.startswith("/"):
            path = "/" + path
        url = self._base_url + path
        if query:
            filtered = {k: v for k, v in query.items() if v is not None}
            if filtered:
                url = url + "?" + urllib.parse.urlencode(filtered, doseq=True)
        return url

    def _build_headers(
        self,
        method: str,
        idempotency_key: Optional[str],
        extra: Optional[Mapping[str, str]],
    ) -> Dict[str, str]:
        headers: Dict[str, str] = {
            "Authorization": f"Bearer {self._api_key}",
            "Accept": "application/json",
            "User-Agent": self._user_agent,
        }
        if method not in _READS:
            headers["Content-Type"] = "application/json"
            key = idempotency_key or str(uuid.uuid4())
            headers["Idempotency-Key"] = key
        # why: header names have no case; a second spelling replaces the first
        names = {name.lower(): name for name in headers}
        for name, value in (extra or {}).items():
            headers[names.setdefault(name.lower(), name)] = value
        return headers

    @staticmethod
    def _cache_key(method: str, full_url: str, headers: Mapping[str, str]) -> str:
        # why: a cache backend can be shared by clients of different keys; the digest keeps
        # their answers apart without storing a key
        scope = hashlib.sha256(headers["Authorization"].encode("utf-8")).hexdigest()
        return f"{method} {full_url} {scope}"

    def _summarize_request(
        self,
        method: str,
        path: str,
        query: Optional[Mapping[str, Any]],
        body: Optional[Mapping[str, Any]],
    ) -> Dict[str, Any]:
        body_shape: Optional[Dict[str, Any]] = None
        if body is not None:
            body_shape = {"keys": sorted(body.keys()), "size": len(json.dumps(body))}
        return {
            "method": method,
            "path": path,
            "query": dict(query) if query else None,
            "body_shape": body_shape,
            # why: explicit redaction so a logger that captures the summary can't leak the key
            "authorization": redact_bearer(self._api_key),
        }

    def _perform(
        self,
        method: str,
        url: str,
        headers: Mapping[str, str],
        body: Optional[bytes],
    ) -> Response:
        req = urllib.request.Request(url=url, data=body, method=method)
        for k, v in headers.items():
            req.add_header(k, v)

        log_payload: Dict[str, Any] = {
            "phase": "request",
            "method": method,
            "url": url,
            "headers": {**headers, "Authorization": redact_bearer(self._api_key)},
        }
        self._log(log_payload)

        # why: urlopen `timeout` covers connect+read; the SDK exposes both for
        # symmetry with other languages -- we apply the larger of the two.
        timeout = max(self._connect_timeout, self._read_timeout)
        try:
            raw = self._opener(req, timeout=timeout)
        except urllib.error.HTTPError as exc:
            return self._read_http_error(exc)
        except urllib.error.URLError as exc:
            raise self._classify_url_error(exc) from exc
        except socket.timeout as exc:
            raise TimeoutError(
                f"Request timed out after {timeout}s",
            ) from exc
        except (ConnectionError, OSError) as exc:
            raise NetworkError(f"Network error: {exc}") from exc

        try:
            return self._read_http_response(raw)
        except socket.timeout as exc:
            raise TimeoutError(f"No complete answer after {timeout}s") from exc
        except (http.client.HTTPException, OSError) as exc:
            raise NetworkError(f"The answer was cut short: {exc}") from exc

    def _read_http_response(self, raw: Any) -> Response:
        status = int(getattr(raw, "status", None) or raw.getcode())
        headers = self._headers_to_dict(raw.headers)
        body_bytes: bytes = raw.read()
        try:
            raw.close()
        except Exception:  # noqa: BLE001 -- best-effort cleanup
            pass
        body_text = body_bytes.decode("utf-8", errors="replace")
        parsed = self._parse_json(body_text)
        request_id = headers.get("X-Request-Id") or headers.get("x-request-id")
        self._log(
            {
                "phase": "response",
                "status": status,
                "request_id": request_id,
                "headers": headers,
            }
        )
        return Response(status, headers, body_text, parsed, request_id)

    def _read_http_error(self, exc: urllib.error.HTTPError) -> Response:
        status = exc.code
        headers = self._headers_to_dict(exc.headers) if exc.headers else {}
        try:
            body_bytes = exc.read()
        except Exception:  # noqa: BLE001
            body_bytes = b""
        body_text = body_bytes.decode("utf-8", errors="replace")
        parsed = self._parse_json(body_text)
        request_id = headers.get("X-Request-Id") or headers.get("x-request-id")
        self._log(
            {
                "phase": "response",
                "status": status,
                "request_id": request_id,
                "headers": headers,
            }
        )
        return Response(status, headers, body_text, parsed, request_id)

    @staticmethod
    def _headers_to_dict(headers: Any) -> Dict[str, str]:
        if hasattr(headers, "items"):
            return {str(k): str(v) for k, v in headers.items()}
        return {}

    @staticmethod
    def _parse_json(text: str) -> JsonType:
        if not text:
            return None
        try:
            return json.loads(text)  # type: ignore[no-any-return]
        except json.JSONDecodeError:
            return None

    @staticmethod
    def _require_whole_answer(
        response: Response,
        required_keys: Sequence[str],
        request_summary: Mapping[str, Any],
        attempts: int,
    ) -> None:
        """A body that has to be JSON and is not, or lacks a required key, is no answer.

        An empty model would hide it.
        """
        problem: Optional[str] = None
        cause: Optional[Exception] = None
        content_type = response.headers.get("Content-Type") or response.headers.get("content-type")
        is_json = bool(required_keys) or "application/json" in (content_type or "")
        if response.json is None and response.body and is_json:
            try:
                json.loads(response.body)
            except json.JSONDecodeError as exc:
                problem, cause = "with a body that is not valid JSON", exc
        missing = missing_key(response.json, required_keys)
        if problem is None and missing is not None:
            method, path = request_summary["method"], request_summary["path"]
            problem = f'to {method} {path} without a valid "{missing}"'
        if problem is not None:
            raise TransportError(
                f"The API answered {response.status} {problem}",
                error_code="INVALID_RESPONSE",
                http_status=response.status,
                request_id=response.request_id,
                response_body=response.body,
                request_summary=request_summary,
                attempts=attempts,
            ) from cause

    def _classify_url_error(self, exc: urllib.error.URLError) -> TransportError:
        reason = exc.reason
        if isinstance(reason, ssl.SSLError):
            return TlsError(f"TLS error: {reason}")
        if isinstance(reason, socket.timeout):
            return TimeoutError(f"Connection timed out: {reason}")
        return NetworkError(f"Network error: {reason}")

    def _capture_rate_limit(self, headers: Mapping[str, str]) -> None:
        def _int(name: str) -> Optional[int]:
            value = headers.get(name) or headers.get(name.lower())
            if value is None:
                return None
            try:
                return int(value)
            except ValueError:
                return None

        self.last_rate_limit = RateLimitSnapshot(
            limit=_int("X-RateLimit-Limit"),
            remaining=_int("X-RateLimit-Remaining"),
            reset=_int("X-RateLimit-Reset"),
        )

    @staticmethod
    def _should_retry_error(exc: TesoteError, may_repeat: bool) -> bool:
        # why: the API may have acted on a request whose answer never came
        return may_repeat and isinstance(exc, (TimeoutError, NetworkError))

    @staticmethod
    def _should_retry_status(exc: ApiError, may_repeat: bool) -> bool:
        # why: neither clears within a backoff -- a query too heavy for the server, and the
        # per-account sync limit
        if isinstance(exc, (QueryTimeoutError, SyncRateLimitExceededError)):
            return False
        if (exc.retry_after or 0) > _MAX_RETRY_AFTER:
            return False
        # why: 429 refuses a request before acting on it; after 502/503/504 it may have acted
        return exc.http_status in _RETRY_STATUS and (may_repeat or exc.http_status == 429)

    @staticmethod
    def _retry_after(response: Response) -> Optional[float]:
        header = response.headers.get("Retry-After") or response.headers.get("retry-after")
        wait = parse_seconds(header)
        if wait is None and isinstance(response.json, dict):
            wait = parse_seconds(response.json.get("retry_after"))
        return wait

    def _build_api_error(
        self,
        response: Response,
        wait: Optional[float],
        *,
        request_summary: Mapping[str, Any],
        attempts: int,
    ) -> ApiError:
        envelope: Dict[str, Any] = {}
        if isinstance(response.json, dict):
            envelope = response.json
        error_code = envelope.get("error_code")
        error_id = envelope.get("error_id")
        message = envelope.get("error") or f"HTTP {response.status}"

        cls = classify_api_error(error_code, response.status)
        return cls(
            message,
            error_code=error_code,
            http_status=response.status,
            request_id=response.request_id,
            error_id=error_id,
            retry_after=None if wait is None else math.ceil(wait),
            response_body=response.body,
            request_summary=request_summary,
            attempts=attempts,
        )

    def _log(self, payload: Mapping[str, Any]) -> None:
        if self._logger is None:
            return
        try:
            self._logger(payload)
        except Exception:  # noqa: BLE001 -- a misbehaving logger must not break a request
            pass


__all__ = [
    "Transport",
    "Response",
    "RetryPolicy",
    "RateLimitSnapshot",
    "CacheBackend",
    "InMemoryLRUCache",
    "LoggerCallback",
    "DEFAULT_BASE_URL",
    "DEFAULT_CONNECT_TIMEOUT",
    "DEFAULT_READ_TIMEOUT",
]
