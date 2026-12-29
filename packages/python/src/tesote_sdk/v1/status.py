"""v1 status / whoami endpoints (`/status`, `/whoami`)."""

from __future__ import annotations

from .._operations import call
from ..models import StatusResponse, WhoAmI
from ..transport import Transport


class StatusResource:
    """`/status` (no auth) and `/whoami` (auth)."""

    def __init__(self, transport: Transport) -> None:
        self._transport = transport

    def status(self) -> StatusResponse:
        """GET /status. Always succeeds."""
        body = call(self._transport, "GET /status", expects="status")
        return StatusResponse.from_dict(body)

    def whoami(self) -> WhoAmI:
        """GET /whoami. Requires auth."""
        body = call(self._transport, "GET /whoami", expects="client")
        return WhoAmI.from_dict(body)


__all__ = ["StatusResource"]
