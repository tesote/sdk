package com.tesote.sdk.models;

import com.fasterxml.jackson.annotation.JsonAlias;
import com.fasterxml.jackson.annotation.JsonIgnoreProperties;
import com.fasterxml.jackson.annotation.JsonProperty;

import java.util.List;

/**
 * One page of {@code GET /v2/accounts/{id}/sync_sessions}. {@code total} is the number
 * of sessions on this page. {@code limit} and {@code offset} are the ones of the
 * request, and {@code hasMore} is true when the page is full.
 */
@JsonIgnoreProperties(ignoreUnknown = true)
public record SyncSessionsPage(
        @JsonProperty("sessions") @JsonAlias("sync_sessions") List<SyncSession> syncSessions,
        @JsonProperty("limit") Integer limit,
        @JsonProperty("offset") Integer offset,
        @JsonProperty("has_more") Boolean hasMore,
        @JsonProperty("total") Integer total
) {
    /** Without {@code total}. */
    public SyncSessionsPage(List<SyncSession> syncSessions, Integer limit, Integer offset, Boolean hasMore) {
        this(syncSessions, limit, offset, hasMore, null);
    }
}
