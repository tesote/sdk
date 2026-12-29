using System;
using System.Threading;
using System.Threading.Tasks;
using Tesote.Sdk.Internal;
using Tesote.Sdk.Models;

namespace Tesote.Sdk.V2;

/// <summary>
/// v2 Accounts resource. Same shape as v1 plus a sync trigger; transaction listing,
/// export, and sync live on dedicated client classes.
/// </summary>
public sealed class AccountsClient
{
    private readonly Transport _transport;

    internal AccountsClient(Transport transport)
    {
        _transport = transport;
    }

    /// <summary>List accounts with page-based pagination.</summary>
    public async Task<AccountListResponse> ListAsync(
        int? page = null,
        int? perPage = null,
        string? include = null,
        string? sort = null,
        CancellationToken ct = default)
    {
        var operation = new Operation("GET /v2/accounts")
        {
            Params = new Params()
                .Add("page", page)
                .Add("per_page", perPage)
                .Add("include", include)
                .Add("sort", sort),
            CacheTtl = TimeSpan.FromMinutes(1),
        };
        return await operation.ReadAsync<AccountListResponse>(_transport, "accounts", ct).ConfigureAwait(false);
    }

    /// <summary>Fetch a single account by id.</summary>
    public async Task<Account> GetAsync(string accountId, CancellationToken ct = default)
    {
        ArgumentException.ThrowIfNullOrEmpty(accountId);
        var operation = new Operation("GET /v2/accounts/{account_id}", accountId) { CacheTtl = TimeSpan.FromMinutes(5) };
        return await operation.ReadFromAsync<Account>(_transport, "account", ct).ConfigureAwait(false);
    }

    /// <summary>
    /// Start a bank sync of an account; read <see cref="SyncSessionsClient"/> for the outcome. It opens a
    /// session at the bank, so it is not sent again when its answer is lost.
    /// </summary>
    public async Task<SyncStartResponse> SyncAsync(
        string accountId,
        string? idempotencyKey = null,
        CancellationToken ct = default)
    {
        ArgumentException.ThrowIfNullOrEmpty(accountId);
        var operation = new Operation("POST /v2/accounts/{account_id}/sync", accountId) { IdempotencyKey = idempotencyKey };
        return await operation.ReadAsync<SyncStartResponse>(_transport, "sync_session_id", ct).ConfigureAwait(false);
    }
}
