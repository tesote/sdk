package com.tesote.sdk.v2;

import com.tesote.sdk.Transport;
import com.tesote.sdk.internal.Operation;
import com.tesote.sdk.internal.Params;
import com.tesote.sdk.models.Account;
import com.tesote.sdk.models.AccountSyncResponse;
import com.tesote.sdk.models.AccountsPage;

import java.time.Duration;
import java.util.Objects;

/**
 * v2 accounts: list + get (same shape as v1) plus a {@code sync} mutation.
 */
public final class AccountsClient {
    private static final Duration LIST_CACHE = Duration.ofMinutes(1);
    private static final Duration GET_CACHE = Duration.ofMinutes(5);

    private final Transport transport;

    public AccountsClient(Transport transport) { this.transport = transport; }

    public AccountsPage list() { return list(new ListParams()); }

    public AccountsPage list(ListParams params) {
        Objects.requireNonNull(params, "params");
        return Operation.of("GET /v2/accounts")
                .with(Params.of()
                        .put("page", params.page)
                        .put("per_page", params.perPage)
                        .put("include", params.include)
                        .put("sort", params.sort))
                .cacheTtl(LIST_CACHE)
                .read(transport, "accounts", AccountsPage.class);
    }

    public Account get(String id) {
        Objects.requireNonNull(id, "id");
        return Operation.of("GET /v2/accounts/{account_id}", id)
                .cacheTtl(GET_CACHE)
                .readFrom(transport, "account", Account.class);
    }

    /**
     * Start a bank sync of the account; read SyncSessionsClient for the outcome. It opens
     * a session at the bank, so it is not sent again when its answer is lost.
     *
     * @param idempotencyKey sent as Idempotency-Key, for tracing: the API does not read it.
     */
    public AccountSyncResponse sync(String id, String idempotencyKey) {
        Objects.requireNonNull(id, "id");
        return Operation.of("POST /v2/accounts/{account_id}/sync", id)
                .idempotencyKey(idempotencyKey)
                .read(transport, "sync_session_id", AccountSyncResponse.class);
    }

    public AccountSyncResponse sync(String id) { return sync(id, null); }

    public static final class ListParams {
        public Integer page;
        public Integer perPage;
        public String include;
        public String sort;

        public ListParams page(int v) { this.page = v; return this; }
        public ListParams perPage(int v) { this.perPage = v; return this; }
        public ListParams include(String v) { this.include = v; return this; }
        public ListParams sort(String v) { this.sort = v; return this; }
    }
}
