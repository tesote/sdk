using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;
using Tesote.Sdk.Errors;
using Tesote.Sdk.Internal;
using Tesote.Sdk.Models;

namespace Tesote.Sdk.V2;

/// <summary>
/// v2 Transactions resource. Per-account list/export/sync, plus the cross-account
/// lookup, bulk fetch, and search endpoints.
/// </summary>
public sealed class TransactionsClient
{
    private const int SearchMaxPerPage = 250;
    private const int BulkMaxPerPage = 1000;

    // What a search takes and the API does not count as a filter.
    private static readonly string[] NoFilter = ["page", "per_page", "start_date", "end_date"];

    private readonly Transport _transport;

    internal TransactionsClient(Transport transport)
    {
        _transport = transport;
    }

    /// <summary>
    /// Filter parameters of the v2 transaction endpoints. A search has no <see cref="Scope"/> and no cursors;
    /// an export has neither, nor <see cref="Page"/> and <see cref="PerPage"/>. Setting one of those there
    /// throws a <see cref="ConfigException"/>.
    /// </summary>
    public sealed class ListFilters
    {
        /// <summary>ISO8601 date — earliest tesote-imported date to include.</summary>
        public string? StartDate { get; set; }
        /// <summary>ISO8601 date — latest tesote-imported date to include.</summary>
        public string? EndDate { get; set; }
        /// <summary>Server-side scope name (per docs).</summary>
        public string? Scope { get; set; }
        /// <summary>1-indexed page number.</summary>
        public int? Page { get; set; }
        /// <summary>Page size, default 50, max 100.</summary>
        public int? PerPage { get; set; }
        /// <summary>Cursor — fetch transactions after this id.</summary>
        public string? TransactionsAfterId { get; set; }
        /// <summary>Cursor — fetch transactions before this id.</summary>
        public string? TransactionsBeforeId { get; set; }
        /// <summary>ISO8601 — transaction-date floor.</summary>
        public string? TransactionDateAfter { get; set; }
        /// <summary>ISO8601 — transaction-date ceiling.</summary>
        public string? TransactionDateBefore { get; set; }
        /// <summary>ISO8601 — server-side <c>created_at</c> floor.</summary>
        public string? CreatedAfter { get; set; }
        /// <summary>ISO8601 — server-side <c>updated_at</c> floor.</summary>
        public string? UpdatedAfter { get; set; }
        /// <summary>Numeric — minimum amount (signed).</summary>
        public decimal? AmountMin { get; set; }
        /// <summary>Numeric — maximum amount.</summary>
        public decimal? AmountMax { get; set; }
        /// <summary>Numeric — exact amount match.</summary>
        public decimal? Amount { get; set; }
        /// <summary>Status filter (e.g. <c>posted</c>, <c>pending</c>).</summary>
        public string? Status { get; set; }
        /// <summary>Filter by category id.</summary>
        public string? CategoryId { get; set; }
        /// <summary>Filter by counterparty id.</summary>
        public string? CounterpartyId { get; set; }
        /// <summary>Search string (description / counterparty name).</summary>
        public string? Q { get; set; }
        /// <summary>Type filter (per docs).</summary>
        public string? Type { get; set; }
        /// <summary>Reference-code filter.</summary>
        public string? ReferenceCode { get; set; }

        /// <summary>The bank's own reference; matches the whole value.</summary>
        public string? ExternalServiceId { get; set; }

        internal Params Build()
        {
            return new Params()
                .Add("start_date", StartDate)
                .Add("end_date", EndDate)
                .Add("scope", Scope)
                .Add("page", Page)
                .Add("per_page", PerPage)
                .Add("transactions_after_id", TransactionsAfterId)
                .Add("transactions_before_id", TransactionsBeforeId)
                .Add("transaction_date_after", TransactionDateAfter)
                .Add("transaction_date_before", TransactionDateBefore)
                .Add("created_after", CreatedAfter)
                .Add("updated_after", UpdatedAfter)
                .Add("amount_min", AmountMin)
                .Add("amount_max", AmountMax)
                .Add("amount", Amount)
                .Add("status", Status)
                .Add("category_id", CategoryId)
                .Add("counterparty_id", CounterpartyId)
                .Add("q", Q)
                .Add("type", Type)
                .Add("reference_code", ReferenceCode)
                .Add("external_service_id", ExternalServiceId);
        }
    }

    /// <summary>
    /// List transactions for an account. To read every page, follow <c>Pagination.AfterId</c> with
    /// transactions-after-id while <c>HasMore</c>. With only transactions-before-id a page goes
    /// backwards, newest first: follow <c>BeforeId</c>.
    /// </summary>
    public async Task<TransactionListResponse> ListForAccountAsync(
        string accountId,
        ListFilters? filters = null,
        CancellationToken ct = default)
    {
        ArgumentException.ThrowIfNullOrEmpty(accountId);
        var operation = new Operation("GET /v2/accounts/{account_id}/transactions", accountId)
        {
            Params = (filters ?? new ListFilters()).Build(),
            CacheTtl = TimeSpan.FromMinutes(1),
        };
        return await operation.ReadAsync<TransactionListResponse>(_transport, ct).ConfigureAwait(false);
    }

    /// <summary>Export transactions as CSV or JSON file. Returns raw bytes plus content-type.</summary>
    public Task<RawResponse> ExportAsync(
        string accountId,
        string format = "csv",
        ListFilters? filters = null,
        CancellationToken ct = default)
    {
        ArgumentException.ThrowIfNullOrEmpty(format);
        return ExportAsync(accountId, new ExportRequest { Format = format, Filters = filters }, ct);
    }

    /// <summary>Settings of an export.</summary>
    public sealed class ExportRequest
    {
        /// <summary><c>csv</c> or <c>json</c>.</summary>
        public string Format { get; set; } = "csv";
        /// <summary>Starts a CSV with a byte order mark, for spreadsheet programs.</summary>
        public bool? Bom { get; set; }
        /// <summary>Which transactions; no scope, pages or cursors.</summary>
        public ListFilters? Filters { get; set; }
    }

    /// <summary>Export transactions as CSV or JSON file. Returns raw bytes plus content-type.</summary>
    public async Task<RawResponse> ExportAsync(string accountId, ExportRequest request, CancellationToken ct = default)
    {
        ArgumentException.ThrowIfNullOrEmpty(accountId);
        ArgumentNullException.ThrowIfNull(request);
        var operation = new Operation("GET /v2/accounts/{account_id}/transactions/export", accountId)
        {
            Params = (request.Filters ?? new ListFilters()).Build().Add("format", request.Format).Add("bom", request.Bom),
        };
        return await operation.DownloadAsync(_transport, ct).ConfigureAwait(false);
    }

    /// <summary>Sync request body for POST /v2/.../transactions/sync.</summary>
    public sealed class SyncRequest
    {
        /// <summary>
        /// The account, for <see cref="SyncLegacyAsync"/>. <see cref="SyncAsync"/> takes it as an argument.
        /// </summary>
        public string? AccountId { get; set; }
        /// <summary>Number of transactions to fetch (1..1000).</summary>
        public int? Count { get; set; }
        /// <summary>
        /// The <c>NextCursor</c> of the page before. Without it, or with <c>"now"</c>, the API goes on from the
        /// position it stored for this API key and moves it, so such a call is never sent twice.
        /// </summary>
        public string? Cursor { get; set; }
        /// <summary>Not a parameter of the API; see <see cref="SyncOptions"/>.</summary>
        public SyncOptions? Options { get; set; }
    }

    /// <summary>Optional flag bag for <see cref="SyncRequest"/>.</summary>
    public sealed class SyncOptions
    {
        /// <summary>
        /// Not a parameter of the API: a setting of the workspace decides. True throws a
        /// <see cref="ConfigException"/>. Leave it out.
        /// </summary>
        public bool? IncludeRunningBalance { get; set; }
    }

    /// <summary>What was added, modified and removed in an account since a cursor.</summary>
    public async Task<SyncResult> SyncAsync(
        string accountId,
        SyncRequest request,
        string? idempotencyKey = null,
        CancellationToken ct = default)
    {
        ArgumentException.ThrowIfNullOrEmpty(accountId);
        ArgumentNullException.ThrowIfNull(request);
        if (request.AccountId is not null && request.AccountId != accountId)
        {
            throw new ConfigException("request.AccountId differs from the accountId argument");
        }
        var operation = new Operation("POST /v2/accounts/{account_id}/transactions/sync", accountId)
        {
            Params = SyncParams(request),
            RetrySafe = HasOwnCursor(request),
            IdempotencyKey = idempotencyKey,
        };
        return await operation.ReadAsync<SyncResult>(_transport, ct).ConfigureAwait(false);
    }

    /// <summary>
    /// <see cref="SyncAsync"/> over the older route, with the account in <see cref="SyncRequest.AccountId"/>.
    /// </summary>
    public async Task<SyncResult> SyncLegacyAsync(
        SyncRequest request,
        string? idempotencyKey = null,
        CancellationToken ct = default)
    {
        ArgumentNullException.ThrowIfNull(request);
        if (string.IsNullOrWhiteSpace(request.AccountId))
        {
            throw new ConfigException("request.AccountId is required");
        }
        var operation = new Operation("POST /v2/transactions/sync")
        {
            Params = SyncParams(request).Add("tesote_account_id", request.AccountId),
            RetrySafe = HasOwnCursor(request),
            IdempotencyKey = idempotencyKey,
        };
        return await operation.ReadAsync<SyncResult>(_transport, ct).ConfigureAwait(false);
    }

    private static Params SyncParams(SyncRequest request)
    {
        if (request.Options?.IncludeRunningBalance == true)
        {
            throw new ConfigException("IncludeRunningBalance is not a parameter: a setting of the workspace decides");
        }
        return new Params().Add("count", request.Count).Add("cursor", request.Cursor);
    }

    // why: without a cursor of its own the call moves the position the API stored.
    private static bool HasOwnCursor(SyncRequest request) => request.Cursor?.Trim() is not (null or "" or "now");

    /// <summary>Fetch a single transaction by id.</summary>
    public async Task<Transaction> GetAsync(string transactionId, CancellationToken ct = default)
    {
        ArgumentException.ThrowIfNullOrEmpty(transactionId);
        var operation = new Operation("GET /v2/transactions/{transaction_id}", transactionId) { CacheTtl = TimeSpan.FromMinutes(5) };
        return await operation.ReadFromAsync<Transaction>(_transport, "transaction", ct).ConfigureAwait(false);
    }

    /// <summary>
    /// One page of transactions for each of up to 100 accounts. <paramref name="limit"/> is another name for
    /// <paramref name="perPage"/>, up to 1000. <paramref name="offset"/> is sent as the page, so it must be a
    /// multiple of <paramref name="limit"/>.
    /// </summary>
    public Task<BulkResponse> BulkAsync(
        IReadOnlyList<string> accountIds,
        int? page = null,
        int? perPage = null,
        int? limit = null,
        int? offset = null,
        string? idempotencyKey = null,
        CancellationToken ct = default)
    {
        ArgumentNullException.ThrowIfNull(accountIds);
        var parameters = new Params()
            .Add("account_ids", accountIds)
            .Add("page", page)
            .Add("per_page", perPage)
            .AddPage(limit, offset, BulkMaxPerPage);
        return SendBulkAsync(parameters, idempotencyKey, ct);
    }

    /// <summary>Settings of a bulk fetch.</summary>
    public sealed class BulkRequest
    {
        /// <summary>Up to 100 accounts.</summary>
        public IReadOnlyList<string> AccountIds { get; set; } = [];
        /// <summary>1-indexed page number, the same for every account.</summary>
        public int? Page { get; set; }
        /// <summary>Rows per account, up to 1000.</summary>
        public int? PerPage { get; set; }
        /// <summary>ISO8601 date floor.</summary>
        public string? StartDate { get; set; }
        /// <summary>ISO8601 date ceiling.</summary>
        public string? EndDate { get; set; }
    }

    /// <summary>One page of transactions for each of up to 100 accounts.</summary>
    public Task<BulkResponse> BulkAsync(BulkRequest request, string? idempotencyKey = null, CancellationToken ct = default)
    {
        ArgumentNullException.ThrowIfNull(request);
        var parameters = new Params()
            .Add("account_ids", request.AccountIds)
            .Add("page", request.Page)
            .Add("per_page", request.PerPage)
            .Add("start_date", request.StartDate)
            .Add("end_date", request.EndDate);
        return SendBulkAsync(parameters, idempotencyKey, ct);
    }

    private async Task<BulkResponse> SendBulkAsync(Params parameters, string? idempotencyKey, CancellationToken ct)
    {
        var operation = new Operation("POST /v2/transactions/bulk")
        {
            Params = parameters,
            RetrySafe = true, // why: it only reads; POST carries the list of accounts.
            IdempotencyKey = idempotencyKey,
        };
        var answer = await operation.ReadAsync<BulkResponse>(_transport, ct).ConfigureAwait(false);
        // why: the total is capped by the API, so a full page is the sign that there is another.
        return new BulkResponse(answer.BulkResults.Select(result => result with
        {
            Pagination = result.Pagination with { HasMore = result.Transactions.Count >= result.Pagination.PerPage },
        }).ToList());
    }

    /// <summary>
    /// Find transactions across every account the API key can read. It needs <paramref name="query"/>,
    /// <paramref name="accountId"/> or a filter; a page, StartDate and EndDate alone are not enough.
    /// <paramref name="limit"/> is another name for <see cref="ListFilters.PerPage"/>, up to 250.
    /// <paramref name="offset"/> is sent as the page, so it must be a multiple of <paramref name="limit"/>.
    /// </summary>
    public async Task<SearchResult> SearchAsync(
        string? query,
        string? accountId = null,
        int? limit = null,
        int? offset = null,
        ListFilters? filters = null,
        CancellationToken ct = default)
    {
        var parameters = (filters ?? new ListFilters()).Build()
            .Add("q", string.IsNullOrEmpty(query) ? null : query)
            .Add("tesote_account_id", accountId);
        if (!parameters.Values.Keys.Except(NoFilter).Any())
        {
            throw new ArgumentException(
                "Give a query, an account or a filter; to the API a page, StartDate and EndDate are none.", nameof(query));
        }
        var operation = new Operation("GET /v2/transactions/search")
        {
            Params = parameters.AddPage(limit, offset, SearchMaxPerPage),
        };
        var found = await operation.ReadAsync<SearchResult>(_transport, ct).ConfigureAwait(false);
        return found with { Total = found.Pagination!.TotalCount };
    }
}
