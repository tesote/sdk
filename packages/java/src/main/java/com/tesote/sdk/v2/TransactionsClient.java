package com.tesote.sdk.v2;

import com.tesote.sdk.Transport;
import com.tesote.sdk.errors.ConfigException;
import com.tesote.sdk.internal.Operation;
import com.tesote.sdk.internal.Params;
import com.tesote.sdk.models.BulkResponse;
import com.tesote.sdk.models.SyncTransactionsResponse;
import com.tesote.sdk.models.Transaction;
import com.tesote.sdk.models.TransactionsExport;
import com.tesote.sdk.models.TransactionsPage;
import com.tesote.sdk.models.TransactionsSearchResponse;

import java.time.Duration;
import java.util.List;
import java.util.Objects;

/**
 * v2 transactions: nested list, sync (cursor + legacy), get, bulk read,
 * search, export.
 */
public final class TransactionsClient {
    private static final Duration GET_CACHE = Duration.ofMinutes(5);
    private static final Duration LIST_CACHE = Duration.ofMinutes(1);
    private static final int SEARCH_MAX_PER_PAGE = 250;
    private static final int BULK_MAX_PER_PAGE = 1000;

    private final Transport transport;

    public TransactionsClient(Transport transport) { this.transport = transport; }

    public TransactionsPage listForAccount(String accountId) {
        return listForAccount(accountId, new ListParams());
    }

    /**
     * One page. To read every page, follow {@code pagination().afterId()} with
     * {@code transactionsAfterId} while {@code hasMore()}. With only
     * {@code transactionsBeforeId} a page goes backwards, newest first: follow
     * {@code beforeId()}.
     */
    public TransactionsPage listForAccount(String accountId, ListParams params) {
        Objects.requireNonNull(accountId, "accountId");
        Objects.requireNonNull(params, "params");
        return Operation.of("GET /v2/accounts/{account_id}/transactions", accountId)
                .with(params.toParams())
                .cacheTtl(LIST_CACHE)
                .read(transport, TransactionsPage.class);
    }

    public Transaction get(String id) {
        Objects.requireNonNull(id, "id");
        return Operation.of("GET /v2/transactions/{transaction_id}", id)
                .cacheTtl(GET_CACHE)
                .readFrom(transport, "transaction", Transaction.class);
    }

    /**
     * What was added, modified and removed in an account since a cursor.
     *
     * <p>Give the {@code nextCursor()} of the page before. Without a cursor, or with
     * {@code now}, the API goes on from the position it stored for this API key and
     * moves it, so such a call is never sent twice.
     */
    public SyncTransactionsResponse sync(String accountId, SyncRequest request) {
        Objects.requireNonNull(accountId, "accountId");
        Objects.requireNonNull(request, "request");
        if (request.accountId != null && !request.accountId.equals(accountId)) {
            throw new ConfigException("request.accountId differs from the accountId argument");
        }
        return sync(Operation.of("POST /v2/accounts/{account_id}/transactions/sync", accountId),
                Params.of(), request);
    }

    /** {@link #sync} over the older route, with the account in {@code request.accountId}. */
    public SyncTransactionsResponse syncLegacy(SyncRequest request) {
        Objects.requireNonNull(request, "request");
        if (request.accountId == null || request.accountId.isBlank()) {
            throw new ConfigException("request.accountId is required");
        }
        return sync(Operation.of("POST /v2/transactions/sync"),
                Params.of().put("tesote_account_id", request.accountId), request);
    }

    private SyncTransactionsResponse sync(Operation operation, Params params, SyncRequest request) {
        if (Boolean.TRUE.equals(request.includeRunningBalance)) {
            throw new ConfigException("includeRunningBalance is not a parameter: a setting of the workspace decides");
        }
        String cursor = request.cursor == null ? "" : request.cursor.strip();
        return operation
                .with(params.put("count", request.count).put("cursor", request.cursor))
                .retrySafe(!cursor.isEmpty() && !cursor.equals("now"))
                .read(transport, SyncTransactionsResponse.class);
    }

    /** One page of transactions for each of up to 100 accounts. */
    public BulkResponse bulk(BulkRequest request) {
        Objects.requireNonNull(request, "request");
        BulkResponse answer = Operation.of("POST /v2/transactions/bulk")
                .with(request.toParams())
                // why: it only reads; POST carries the list of accounts.
                .retrySafe(true)
                .read(transport, BulkResponse.class);
        return new BulkResponse(answer.bulkResults().stream()
                .map(BulkResponse.BulkResult::withHasMore).toList());
    }

    /**
     * Transactions across every account the API key can read. Needs {@code q}, an account or a
     * filter: a page, {@code startDate} and {@code endDate} alone are none to the API, which
     * answers with an InvalidQueryException.
     */
    public TransactionsSearchResponse search(SearchParams params) {
        Objects.requireNonNull(params, "params");
        TransactionsSearchResponse answer = Operation.of("GET /v2/transactions/search")
                .with(params.toParams())
                .read(transport, TransactionsSearchResponse.class);
        return new TransactionsSearchResponse(answer.transactions(),
                answer.pagination().totalCount(), answer.pagination());
    }

    /**
     * Download a CSV or JSON export of transactions for an account. Returns
     * the raw bytes plus the server-provided filename when present.
     */
    public TransactionsExport export(String accountId, ExportParams params) {
        Objects.requireNonNull(accountId, "accountId");
        Objects.requireNonNull(params, "params");
        Transport.RawResponse raw = Operation.of("GET /v2/accounts/{account_id}/transactions/export", accountId)
                .with(params.toParams())
                .download(transport);
        return new TransactionsExport(
                raw.body(),
                parseFilename(raw.contentDisposition()),
                raw.contentType());
    }

    private static String parseFilename(String contentDisposition) {
        if (contentDisposition == null) return null;
        // why: "attachment; filename=foo.csv" or filename*= variants.
        for (String part : contentDisposition.split(";")) {
            String trim = part.trim();
            if (trim.startsWith("filename=")) {
                String v = trim.substring("filename=".length()).trim();
                if (v.startsWith("\"") && v.endsWith("\"") && v.length() >= 2) {
                    v = v.substring(1, v.length() - 1);
                }
                return v;
            }
        }
        return null;
    }

    /** Body for sync / syncLegacy. */
    public static final class SyncRequest {
        /** The account, for {@link #syncLegacy}. {@link #sync} takes it as an argument. */
        public String accountId;
        public Integer count;
        public String cursor;
        /** Not a parameter of the API: true throws a ConfigException. Leave it out. */
        public Boolean includeRunningBalance;

        public SyncRequest accountId(String v) { this.accountId = v; return this; }
        public SyncRequest count(int v) { this.count = v; return this; }
        public SyncRequest cursor(String v) { this.cursor = v; return this; }
        public SyncRequest includeRunningBalance(boolean v) { this.includeRunningBalance = v; return this; }
    }

    /**
     * Body for {@link #bulk(BulkRequest)}.
     *
     * <p>{@code limit} is another name for {@code perPage}, up to 1000. {@code offset} is
     * sent as the page, so it must be a multiple of {@code limit}.
     */
    public static final class BulkRequest {
        public List<String> accountIds;
        public Integer page;
        public Integer perPage;
        public Integer limit;
        public Integer offset;
        public String startDate;
        public String endDate;

        public BulkRequest accountIds(List<String> v) { this.accountIds = v; return this; }
        public BulkRequest page(int v) { this.page = v; return this; }
        public BulkRequest perPage(int v) { this.perPage = v; return this; }
        public BulkRequest limit(int v) { this.limit = v; return this; }
        public BulkRequest offset(int v) { this.offset = v; return this; }
        public BulkRequest startDate(String v) { this.startDate = v; return this; }
        public BulkRequest endDate(String v) { this.endDate = v; return this; }

        Params toParams() {
            return Params.of()
                    .put("account_ids", accountIds)
                    .put("page", page)
                    .put("per_page", perPage)
                    .put("start_date", startDate)
                    .put("end_date", endDate)
                    .putPage(limit, offset, BULK_MAX_PER_PAGE);
        }
    }

    /**
     * Search filters; reuses the listForAccount filter shape, without scope and cursors.
     *
     * <p>{@code limit} is another name for {@code filters.perPage}, up to 250.
     * {@code offset} is sent as the page, so it must be a multiple of {@code limit}.
     */
    public static final class SearchParams {
        public String q;
        public String accountId;
        public Integer limit;
        public Integer offset;
        public ListParams filters = new ListParams();

        public SearchParams q(String v) { this.q = v; return this; }
        public SearchParams accountId(String v) { this.accountId = v; return this; }
        public SearchParams limit(int v) { this.limit = v; return this; }
        public SearchParams offset(int v) { this.offset = v; return this; }
        public SearchParams filters(ListParams v) { this.filters = v; return this; }

        Params toParams() {
            return (filters == null ? Params.of() : filters.toParams())
                    .put("q", q)
                    .put("tesote_account_id", accountId)
                    .putPage(limit, offset, SEARCH_MAX_PER_PAGE);
        }
    }

    /** Export query params: list filters without scope, pages and cursors, plus {@code format}. */
    public static final class ExportParams {
        public ListParams filters = new ListParams();
        public TransactionsExport.Format format;
        /** Starts a CSV with a byte order mark, for spreadsheet programs. */
        public Boolean bom;

        public ExportParams filters(ListParams v) { this.filters = v; return this; }
        public ExportParams format(TransactionsExport.Format f) { this.format = f; return this; }
        public ExportParams bom(boolean v) { this.bom = v; return this; }

        Params toParams() {
            return (filters == null ? Params.of() : filters.toParams())
                    .put("format", format == null ? null : format.wire())
                    .put("bom", bom);
        }
    }

    /** Full v2 transaction list filter set (used by list, search, export). */
    public static final class ListParams {
        public String startDate;
        public String endDate;
        public String scope;
        public Integer page;
        public Integer perPage;
        public String transactionsAfterId;
        public String transactionsBeforeId;
        public String transactionDateAfter;
        public String transactionDateBefore;
        public String createdAfter;
        public String updatedAfter;
        public String amountMin;
        public String amountMax;
        public String amount;
        public String status;
        public String categoryId;
        public String counterpartyId;
        public String q;
        public String type;
        public String referenceCode;
        /** The bank's own reference; matches the whole value. */
        public String externalServiceId;

        public ListParams startDate(String v) { this.startDate = v; return this; }
        public ListParams endDate(String v) { this.endDate = v; return this; }
        public ListParams scope(String v) { this.scope = v; return this; }
        public ListParams page(int v) { this.page = v; return this; }
        public ListParams perPage(int v) { this.perPage = v; return this; }
        public ListParams transactionsAfterId(String v) { this.transactionsAfterId = v; return this; }
        public ListParams transactionsBeforeId(String v) { this.transactionsBeforeId = v; return this; }
        public ListParams transactionDateAfter(String v) { this.transactionDateAfter = v; return this; }
        public ListParams transactionDateBefore(String v) { this.transactionDateBefore = v; return this; }
        public ListParams createdAfter(String v) { this.createdAfter = v; return this; }
        public ListParams updatedAfter(String v) { this.updatedAfter = v; return this; }
        public ListParams amountMin(String v) { this.amountMin = v; return this; }
        public ListParams amountMax(String v) { this.amountMax = v; return this; }
        public ListParams amount(String v) { this.amount = v; return this; }
        public ListParams status(String v) { this.status = v; return this; }
        public ListParams categoryId(String v) { this.categoryId = v; return this; }
        public ListParams counterpartyId(String v) { this.counterpartyId = v; return this; }
        public ListParams q(String v) { this.q = v; return this; }
        public ListParams type(String v) { this.type = v; return this; }
        public ListParams referenceCode(String v) { this.referenceCode = v; return this; }
        public ListParams externalServiceId(String v) { this.externalServiceId = v; return this; }

        Params toParams() {
            return Params.of()
                    .put("start_date", startDate)
                    .put("end_date", endDate)
                    .put("scope", scope)
                    .put("page", page)
                    .put("per_page", perPage)
                    .put("transactions_after_id", transactionsAfterId)
                    .put("transactions_before_id", transactionsBeforeId)
                    .put("transaction_date_after", transactionDateAfter)
                    .put("transaction_date_before", transactionDateBefore)
                    .put("created_after", createdAfter)
                    .put("updated_after", updatedAfter)
                    .put("amount_min", amountMin)
                    .put("amount_max", amountMax)
                    .put("amount", amount)
                    .put("status", status)
                    .put("category_id", categoryId)
                    .put("counterparty_id", counterpartyId)
                    .put("q", q)
                    .put("type", type)
                    .put("reference_code", referenceCode)
                    .put("external_service_id", externalServiceId);
        }
    }
}
