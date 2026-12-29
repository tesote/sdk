using System;
using System.Threading;
using System.Threading.Tasks;
using Tesote.Sdk.Internal;
using Tesote.Sdk.Models;

namespace Tesote.Sdk.V1;

/// <summary>v1 Transactions resource: per-account listing and single-id lookup.</summary>
public sealed class TransactionsClient
{
    private readonly Transport _transport;

    internal TransactionsClient(Transport transport)
    {
        _transport = transport;
    }

    /// <summary>
    /// List transactions for an account. To read every page, follow <c>Pagination.AfterId</c> with
    /// transactions-after-id while <c>HasMore</c>. With only transactions-before-id a page goes
    /// backwards, newest first: follow <c>BeforeId</c>.
    /// </summary>
    public async Task<TransactionListResponse> ListForAccountAsync(
        string accountId,
        string? startDate = null,
        string? endDate = null,
        string? scope = null,
        int? page = null,
        int? perPage = null,
        string? transactionsAfterId = null,
        string? transactionsBeforeId = null,
        CancellationToken ct = default)
    {
        ArgumentException.ThrowIfNullOrEmpty(accountId);
        var operation = new Operation("GET /v1/accounts/{account_id}/transactions", accountId)
        {
            Params = new Params()
                .Add("start_date", startDate)
                .Add("end_date", endDate)
                .Add("scope", scope)
                .Add("page", page)
                .Add("per_page", perPage)
                .Add("transactions_after_id", transactionsAfterId)
                .Add("transactions_before_id", transactionsBeforeId),
        };
        return await operation.ReadAsync<TransactionListResponse>(_transport, "transactions", ct).ConfigureAwait(false);
    }

    /// <summary>Fetch a single transaction by id.</summary>
    public async Task<Transaction> GetAsync(string transactionId, CancellationToken ct = default)
    {
        ArgumentException.ThrowIfNullOrEmpty(transactionId);
        var operation = new Operation("GET /v1/transactions/{transaction_id}", transactionId) { CacheTtl = TimeSpan.FromMinutes(5) };
        return await operation.ReadFromAsync<Transaction>(_transport, "transaction", ct).ConfigureAwait(false);
    }
}
