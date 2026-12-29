"""v2 status / whoami endpoints (`/v2/status`, `/v2/whoami`)."""

from __future__ import annotations

from .._operations import call
from ..models import StatusResponse, WhoAmI
from ..transport import Transport


class StatusResource:
    """`/v2/status` (no auth) and `/v2/whoami` (auth)."""

    def __init__(self, transport: Transport) -> None:
        self._transport = transport

    def status(self) -> StatusResponse:
        body = call(self._transport, "GET /v2/status", expects="status")
        return StatusResponse.from_dict(body)

    def whoami(self) -> WhoAmI:
        body = call(self._transport, "GET /v2/whoami", expects="client")
        return WhoAmI.from_dict(body)


__all__ = ["StatusResource"]
