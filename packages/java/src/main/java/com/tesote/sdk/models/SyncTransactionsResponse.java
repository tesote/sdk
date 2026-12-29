package com.tesote.sdk.models;

import com.fasterxml.jackson.annotation.JsonIgnoreProperties;
import com.fasterxml.jackson.annotation.JsonProperty;

import java.util.List;

/**
 * Response body for {@code POST /v2/accounts/{id}/transactions/sync} and the
 * legacy {@code POST /v2/transactions/sync}.
 *
 * <p>Persist {@link #nextCursor()} between calls to resume. {@link #cursorUsed()} is
 * where this page starts; {@link #cursorResolvedFrom()} says how the API got it:
 * {@code explicit}, {@code stored}, {@code window_anchor} or {@code beginning}.
 */
@JsonIgnoreProperties(ignoreUnknown = true)
public record SyncTransactionsResponse(
        @JsonProperty("added") List<SyncTransaction> added,
        @JsonProperty("modified") List<SyncTransaction> modified,
        @JsonProperty("removed") List<RemovedTransaction> removed,
        @JsonProperty("next_cursor") String nextCursor,
        @JsonProperty("has_more") Boolean hasMore,
        @JsonProperty("cursor_used") String cursorUsed,
        @JsonProperty("cursor_resolved_from") String cursorResolvedFrom
) {
    /** Without {@code cursorUsed} and {@code cursorResolvedFrom}. */
    public SyncTransactionsResponse(List<SyncTransaction> added, List<SyncTransaction> modified,
                                    List<RemovedTransaction> removed, String nextCursor, Boolean hasMore) {
        this(added, modified, removed, nextCursor, hasMore, null, null);
    }

    @JsonIgnoreProperties(ignoreUnknown = true)
    public record RemovedTransaction(
            @JsonProperty("transaction_id") String transactionId,
            @JsonProperty("account_id") String accountId
    ) {}
}
