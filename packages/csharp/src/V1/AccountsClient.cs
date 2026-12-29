using System;
using System.Threading;
using System.Threading.Tasks;
using Tesote.Sdk.Internal;
using Tesote.Sdk.Models;

namespace Tesote.Sdk.V1;

/// <summary>v1 Accounts resource: list and get.</summary>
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
        var operation = new Operation("GET /v1/accounts")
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
        var operation = new Operation("GET /v1/accounts/{account_id}", accountId) { CacheTtl = TimeSpan.FromMinutes(5) };
        return await operation.ReadFromAsync<Account>(_transport, "account", ct).ConfigureAwait(false);
    }
}
