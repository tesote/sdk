package com.tesote.sdk.models;

import com.fasterxml.jackson.annotation.JsonIgnoreProperties;
import com.fasterxml.jackson.annotation.JsonProperty;

/**
 * Response body for {@code POST /v2/accounts/{id}/sync}.
 */
@JsonIgnoreProperties(ignoreUnknown = true)
public record AccountSyncResponse(
        @JsonProperty("message") String message,
        @JsonProperty("sync_session_id") String syncSessionId,
        @JsonProperty("status") String status,
        @JsonProperty("started_at") String startedAt,
        @JsonProperty("balance_sync") BalanceSync balanceSync
) {
    /** Without {@code balanceSync}. */
    public AccountSyncResponse(String message, String syncSessionId, String status, String startedAt) {
        this(message, syncSessionId, status, startedAt, null);
    }

    /**
     * The balance update the sync asked the bank for: {@code started},
     * {@code in_progress} or {@code unavailable}.
     */
    @JsonIgnoreProperties(ignoreUnknown = true)
    public record BalanceSync(@JsonProperty("status") String status) {}
}
