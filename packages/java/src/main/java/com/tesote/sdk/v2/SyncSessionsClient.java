package com.tesote.sdk.v2;

import com.tesote.sdk.Transport;
import com.tesote.sdk.internal.Operation;
import com.tesote.sdk.internal.Params;
import com.tesote.sdk.models.SyncSession;
import com.tesote.sdk.models.SyncSessionsPage;

import java.util.Objects;

/**
 * Read-only access to per-account sync sessions.
 */
public final class SyncSessionsClient {
    private static final int DEFAULT_LIMIT = 50;
    // why: the API gives at most this many sessions a page, also when asked for more.
    private static final int MAX_LIMIT = 100;

    private final Transport transport;

    public SyncSessionsClient(Transport transport) { this.transport = transport; }

    public SyncSessionsPage list(String accountId) {
        return list(accountId, new ListParams());
    }

    public SyncSessionsPage list(String accountId, ListParams params) {
        Objects.requireNonNull(accountId, "accountId");
        Objects.requireNonNull(params, "params");
        SyncSessionsPage page = Operation.of("GET /v2/accounts/{account_id}/sync_sessions", accountId)
                .with(Params.of()
                        .put("limit", params.limit)
                        .put("offset", params.offset)
                        .put("status", params.status))
                .read(transport, "sessions", SyncSessionsPage.class);
        int limit = params.limit == null ? DEFAULT_LIMIT : Math.min(params.limit, MAX_LIMIT);
        return new SyncSessionsPage(page.syncSessions(), limit, params.offset == null ? 0 : params.offset,
                page.syncSessions().size() >= limit, page.total());
    }

    public SyncSession get(String accountId, String sessionId) {
        Objects.requireNonNull(accountId, "accountId");
        Objects.requireNonNull(sessionId, "sessionId");
        return Operation.of("GET /v2/accounts/{account_id}/sync_sessions/{session_id}", accountId, sessionId)
                .read(transport, "id", SyncSession.class);
    }

    public static final class ListParams {
        public Integer limit;
        public Integer offset;
        public String status;

        public ListParams limit(int v) { this.limit = v; return this; }
        public ListParams offset(int v) { this.offset = v; return this; }
        public ListParams status(String v) { this.status = v; return this; }
    }
}
