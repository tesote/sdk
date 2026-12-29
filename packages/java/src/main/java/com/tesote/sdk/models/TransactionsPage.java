package com.tesote.sdk.models;

import com.fasterxml.jackson.annotation.JsonIgnoreProperties;
import com.fasterxml.jackson.annotation.JsonProperty;

import java.util.List;

/** One page of transactions. With {@code totalCapped} (v2) there are more than {@code total}. */
@JsonIgnoreProperties(ignoreUnknown = true)
public record TransactionsPage(
        @JsonProperty("total") Integer total,
        @JsonProperty("transactions") List<Transaction> transactions,
        @JsonProperty("pagination") CursorPagination pagination,
        @JsonProperty("total_capped") Boolean totalCapped
) {
    /** Without {@code totalCapped}. */
    public TransactionsPage(Integer total, List<Transaction> transactions, CursorPagination pagination) {
        this(total, transactions, pagination, null);
    }
}
