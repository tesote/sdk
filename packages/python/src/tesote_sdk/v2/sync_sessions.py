"""v2 sync_sessions resource: list + get per account."""

from __future__ import annotations

from typing import Iterator, Optional

from .._operations import call
from ..models import SyncSession, SyncSessionList
from ..transport import Transport

_DEFAULT_LIMIT = 50
# The API gives at most this many sessions a page, also when asked for more.
_MAX_LIMIT = 100


class SyncSessionsResource:
    """`/v2/accounts/{id}/sync_sessions` -- list + show."""

    def __init__(self, transport: Transport) -> None:
        self._transport = transport

    def list(
        self,
        account_id: str,
        *,
        limit: Optional[int] = None,
        offset: Optional[int] = None,
        status: Optional[str] = None,
        cache_ttl: Optional[float] = None,
    ) -> SyncSessionList:
        body = call(
            self._transport,
            "GET /v2/accounts/{account_id}/sync_sessions",
            account_id,
            expects="sessions",
            params={"limit": limit, "offset": offset, "status": status},
            cache_ttl=cache_ttl,
        )
        return SyncSessionList.from_dict(
            body,
            limit=_DEFAULT_LIMIT if limit is None else min(limit, _MAX_LIMIT),
            offset=0 if offset is None else offset,
        )

    def iter(
        self,
        account_id: str,
        *,
        status: Optional[str] = None,
        page_size: int = 50,
    ) -> Iterator[SyncSession]:
        """Iterate every sync session for the account using offset pagination."""
        offset = 0
        while True:
            page = self.list(
                account_id, limit=page_size, offset=offset, status=status
            )
            yield from page.sync_sessions
            if not page.has_more:
                return
            offset += len(page.sync_sessions)

    def get(
        self,
        account_id: str,
        session_id: str,
        *,
        cache_ttl: Optional[float] = None,
    ) -> SyncSession:
        body = call(
            self._transport,
            "GET /v2/accounts/{account_id}/sync_sessions/{session_id}",
            account_id,
            session_id,
            expects="id",
            cache_ttl=cache_ttl,
        )
        return SyncSession.from_dict(body)


__all__ = ["SyncSessionsResource"]
