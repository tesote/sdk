"""Methods whose endpoints the API has taken away."""

from __future__ import annotations

from ..errors import EndpointRemovedError


def endpoint_removed(method: str) -> EndpointRemovedError:
    """The error such a method raises. Nothing was sent."""
    return EndpointRemovedError(
        f"{method}: the API no longer has this endpoint, and no other replaces it",
        error_code="ENDPOINT_REMOVED",
    )
