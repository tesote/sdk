package com.tesote.sdk.v1;

import com.tesote.sdk.Transport;
import com.tesote.sdk.internal.Operation;
import com.tesote.sdk.models.Status;
import com.tesote.sdk.models.Whoami;

/**
 * v1 status + whoami. {@code status()} works without an API key.
 */
public final class StatusClient {
    private final Transport transport;

    public StatusClient(Transport transport) { this.transport = transport; }

    /** Public health check. Auth not required server-side. */
    public Status status() {
        return Operation.of("GET /status").read(transport, "status", Status.class);
    }

    /** Identity of the API key owner. Requires auth. */
    public Whoami whoami() {
        return Operation.of("GET /whoami").read(transport, "client", Whoami.class);
    }
}
