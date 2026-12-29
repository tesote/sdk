package com.tesote.sdk.models;

import com.fasterxml.jackson.annotation.JsonIgnoreProperties;
import com.fasterxml.jackson.annotation.JsonProperty;

import java.util.List;

/** One page of a search. {@code total} is {@code pagination().totalCount()}. */
@JsonIgnoreProperties(ignoreUnknown = true)
public record TransactionsSearchResponse(
        @JsonProperty("transactions") List<Transaction> transactions,
        @JsonProperty("total") Integer total,
        @JsonProperty("pagination") Pagination pagination
) {
    /** Without {@code pagination}. */
    public TransactionsSearchResponse(List<Transaction> transactions, Integer total) {
        this(transactions, total, null);
    }

    /** With {@code totalCapped} there are more matches than {@code totalCount}. */
    @JsonIgnoreProperties(ignoreUnknown = true)
    public record Pagination(
            @JsonProperty("page") Integer page,
            @JsonProperty("per_page") Integer perPage,
            @JsonProperty("total_pages") Integer totalPages,
            @JsonProperty("total_count") Integer totalCount,
            @JsonProperty("total_capped") Boolean totalCapped
    ) {}
}
