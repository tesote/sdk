"""Every operation the SDK calls and every parameter name it may send with it.

``bin/check_parity.py`` compares this table with the API description in ``spec/``, and
:func:`send` sends nothing that is not in it.
"""

from __future__ import annotations

import re
from typing import Any, Dict, Iterator, List, Mapping, Optional, Sequence, cast
from urllib.parse import quote

from ._answers import ANSWERS
from .errors import ConfigError
from .transport import Response, Transport

OPERATIONS: Dict[str, List[str]] = {
    "GET /status": [],
    "GET /whoami": [],
    "GET /v1/accounts": ["page", "per_page", "sort", "include"],
    "GET /v1/accounts/{account_id}": [],
    "GET /v1/accounts/{account_id}/transactions": [
        "start_date",
        "end_date",
        "scope",
        "page",
        "per_page",
        "transactions_after_id",
        "transactions_before_id",
    ],
    "GET /v1/transactions/{transaction_id}": [],
    "GET /v2/status": [],
    "GET /v2/whoami": [],
    "GET /v2/accounts": ["page", "per_page", "sort", "include"],
    "GET /v2/accounts/{account_id}": [],
    "POST /v2/accounts/{account_id}/sync": [],
    "GET /v2/accounts/{account_id}/transactions": [
        "start_date",
        "end_date",
        "scope",
        "page",
        "per_page",
        "transactions_after_id",
        "transactions_before_id",
        "transaction_date_after",
        "transaction_date_before",
        "created_after",
        "updated_after",
        "amount_min",
        "amount_max",
        "amount",
        "status",
        "category_id",
        "counterparty_id",
        "q",
        "type",
        "reference_code",
        "external_service_id",
    ],
    "GET /v2/accounts/{account_id}/transactions/export": [
        "format",
        "bom",
        "start_date",
        "end_date",
        "transaction_date_after",
        "transaction_date_before",
        "created_after",
        "updated_after",
        "amount_min",
        "amount_max",
        "amount",
        "status",
        "category_id",
        "counterparty_id",
        "q",
        "type",
        "reference_code",
        "external_service_id",
    ],
    "POST /v2/accounts/{account_id}/transactions/sync": ["count", "cursor"],
    "GET /v2/accounts/{account_id}/sync_sessions": ["status", "limit", "offset"],
    "GET /v2/accounts/{account_id}/sync_sessions/{session_id}": [],
    "POST /v2/transactions/sync": ["tesote_account_id", "count", "cursor"],
    "POST /v2/transactions/bulk": ["account_ids", "page", "per_page", "start_date", "end_date"],
    "GET /v2/transactions/search": [
        "q",
        "tesote_account_id",
        "page",
        "per_page",
        "start_date",
        "end_date",
        "transaction_date_after",
        "transaction_date_before",
        "created_after",
        "updated_after",
        "amount_min",
        "amount_max",
        "amount",
        "status",
        "category_id",
        "counterparty_id",
        "type",
        "reference_code",
        "external_service_id",
    ],
    "GET /v2/transactions/{transaction_id}": [],
}

# Rows per page when neither ``limit`` nor ``per_page`` is given.
_DEFAULT_PER_PAGE = 50


# What the API takes no less than one of.
_SIZES = ("per_page", "limit")


def invalid_argument(message: str) -> ConfigError:
    return ConfigError(message, error_code="INVALID_ARGUMENT")


def send(
    transport: Transport,
    operation: str,
    *ids: str,
    params: Optional[Mapping[str, Any]] = None,
    cache_ttl: Optional[float] = None,
    retry_safe: Optional[bool] = None,
    idempotency_key: Optional[str] = None,
) -> Response:
    """Send one operation. ``params`` go in the query of a GET, in the body of anything else."""
    method, template = operation.split(" ")
    given = {name: value for name, value in (params or {}).items() if value is not None}
    for name in given:
        if name not in OPERATIONS[operation]:
            raise invalid_argument(
                f"{operation} has no parameter {name}; the API would ignore it"
            )
    for name in _SIZES:
        if isinstance(given.get(name), (int, float)) and given[name] < 1:
            raise invalid_argument(f"{name} must be 1 or more")
    return transport.request(
        method,
        _fill_path(template, ids),
        query={k: _query_value(v) for k, v in given.items()} if method == "GET" else None,
        body=given if method != "GET" else None,
        cache_ttl=cache_ttl,
        retry_safe=retry_safe,
        idempotency_key=idempotency_key,
        required_keys=ANSWERS.get(operation, ()),
    )


def call(
    transport: Transport,
    operation: str,
    *ids: str,
    params: Optional[Mapping[str, Any]] = None,
    cache_ttl: Optional[float] = None,
    retry_safe: Optional[bool] = None,
    idempotency_key: Optional[str] = None,
) -> Dict[str, Any]:
    """:func:`send`, and return the JSON object."""
    response = send(
        transport,
        operation,
        *ids,
        params=params,
        cache_ttl=cache_ttl,
        retry_safe=retry_safe,
        idempotency_key=idempotency_key,
    )
    # why: the transport returns no answer without its keys, and only an object has keys
    return cast(Dict[str, Any], response.json)


def merge(named: Mapping[str, Any], others: Mapping[str, Any]) -> Dict[str, Any]:
    """The arguments of a method and those given in a mapping, as one.

    Raises when both have a name, with different values.
    """
    given = {name: value for name, value in named.items() if value is not None}
    for name, value in others.items():
        if value is not None and given.setdefault(name, value) != value:
            raise invalid_argument(f"{name} is given twice, with different values")
    return given


def _query_value(value: Any) -> Any:
    # why: urlencode writes a bool as "True"
    return str(value).lower() if isinstance(value, bool) else value


def _fill_path(template: str, ids: Sequence[str]) -> str:
    rest: Iterator[str] = iter(ids)

    def fill(placeholder: re.Match[str]) -> str:
        value = next(rest, None)
        if not value:
            raise invalid_argument(f"{placeholder.group(1)} is required")
        return quote(str(value), safe="")

    return re.sub(r"\{(\w+)\}", fill, template)


def to_page(params: Mapping[str, Any], max_per_page: int) -> Dict[str, Any]:
    """Give ``limit``/``offset`` as the ``page``/``per_page`` the API reads.

    Raises when they do not name exactly one page.
    """
    paged = {name: value for name, value in params.items() if value is not None}
    limit, offset = paged.pop("limit", None), paged.pop("offset", None)
    if limit is None and offset is None:
        return paged
    if "page" in paged or "per_page" in paged:
        raise invalid_argument("give page and per_page, or limit and offset, not both")
    per_page = _DEFAULT_PER_PAGE if limit is None else limit
    start = 0 if offset is None else offset
    if not isinstance(per_page, int) or not 1 <= per_page <= max_per_page:
        raise invalid_argument(f"limit must be a whole number from 1 to {max_per_page}")
    if not isinstance(start, int) or start < 0 or start % per_page:
        raise invalid_argument(
            f"offset must be a multiple of limit ({per_page}): the API pages by page"
        )
    return {**paged, "per_page": per_page, "page": start // per_page + 1}
