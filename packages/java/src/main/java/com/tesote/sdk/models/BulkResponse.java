package com.tesote.sdk.models;

import com.fasterxml.jackson.annotation.JsonAlias;
import com.fasterxml.jackson.annotation.JsonIgnoreProperties;
import com.fasterxml.jackson.annotation.JsonProperty;

import java.util.List;

@JsonIgnoreProperties(ignoreUnknown = true)
public record BulkResponse(@JsonProperty("results") @JsonAlias("bulk_results") List<BulkResult> bulkResults) {
    /** {@code total} counts this page, {@code pagination().totalCount()} all of the account's transactions. */
    @JsonIgnoreProperties(ignoreUnknown = true)
    public record BulkResult(
            @JsonProperty("account_id") String accountId,
            @JsonProperty("transactions") List<Transaction> transactions,
            @JsonProperty("pagination") CursorPagination pagination,
            @JsonProperty("total") Integer total
    ) {
        /** Without {@code total}. */
        public BulkResult(String accountId, List<Transaction> transactions, CursorPagination pagination) {
            this(accountId, transactions, pagination, null);
        }

        /** With {@code pagination().hasMore()} set: a full page is the sign that there is another. */
        public BulkResult withHasMore() {
            CursorPagination p = pagination;
            if (p == null || p.perPage() == null) return this;
            // why: total_count is capped by the API, so it cannot tell.
            boolean full = transactions.size() >= p.perPage();
            return new BulkResult(accountId, transactions, new CursorPagination(full, p.perPage(),
                    p.afterId(), p.beforeId(), p.currentPage(), p.totalPages(), p.totalCount()), total);
        }
    }
}
