package com.tesote.sdk.v2;

import com.tesote.sdk.Transport;
import com.tesote.sdk.internal.Operation;
import com.tesote.sdk.models.Status;
import com.tesote.sdk.models.Whoami;

/**
 * v2 status + whoami. Mirrors v1; separate path prefix.
 */
public final class StatusClient {
    private final Transport transport;

    public StatusClient(Transport transport) { this.transport = transport; }

    public Status status() {
        return Operation.of("GET /v2/status").read(transport, "status", Status.class);
    }

    public Whoami whoami() {
        return Operation.of("GET /v2/whoami").read(transport, "client", Whoami.class);
    }
}
