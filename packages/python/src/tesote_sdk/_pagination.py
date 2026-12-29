"""Following the ``transactions_after_id`` / ``transactions_before_id`` cursors."""

from __future__ import annotations

from typing import Callable, Iterator, Optional

from .errors import TransportError
from .models import Transaction, TransactionList


def follow_cursor(
    fetch: Callable[[Optional[str], Optional[str]], TransactionList],
    *,
    after_id: Optional[str] = None,
    before_id: Optional[str] = None,
) -> Iterator[Transaction]:
    """Yield every transaction of a cursor-paged list; ``fetch`` takes the after and before ids.

    With only ``before_id`` the walk goes backwards, newest first; any other start goes
    forwards. No page is asked for twice: an answer that has more and names no new cursor
    raises a :class:`TransportError`.
    """
    backwards = before_id is not None and after_id is None
    asked = {before_id if backwards else after_id}
    while True:
        page = fetch(after_id, before_id)
        yield from page.transactions
        info = page.pagination
        if info is None or not info.has_more:
            return
        following = info.before_id if backwards else info.after_id
        if not following or following in asked:
            raise TransportError(
                "The API has more transactions and names no new cursor",
                error_code="INVALID_RESPONSE",
            )
        asked.add(following)
        if backwards:
            before_id = following
        else:
            after_id = following
