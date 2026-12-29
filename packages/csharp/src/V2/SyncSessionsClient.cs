using System;
using System.Threading;
using System.Threading.Tasks;
using Tesote.Sdk.Internal;
using Tesote.Sdk.Models;

namespace Tesote.Sdk.V2;

/// <summary>v2 sync-sessions resource — list and lookup per account.</summary>
public sealed class SyncSessionsClient
{
    private const int DefaultLimit = 50;
    // why: the API gives at most this many sessions a page, also when asked for more.
    private const int MaxLimit = 100;

    private readonly Transport _transport;

    internal SyncSessionsClient(Transport transport)
    {
        _transport = transport;
    }

    /// <summary>List sync sessions for an account, ordered by creation desc.</summary>
    public async Task<SyncSessionListResponse> ListAsync(
        string accountId,
        int? limit = null,
        int? offset = null,
        string? status = null,
        CancellationToken ct = default)
    {
        ArgumentException.ThrowIfNullOrEmpty(accountId);
        var operation = new Operation("GET /v2/accounts/{account_id}/sync_sessions", accountId)
        {
            Params = new Params().Add("limit", limit).Add("offset", offset).Add("status", status),
        };
        var page = await operation.ReadAsync<SyncSessionListResponse>(_transport, "sessions", ct).ConfigureAwait(false);
        var size = Math.Min(limit ?? DefaultLimit, MaxLimit);
        return page with { Limit = size, Offset = offset ?? 0, HasMore = page.SyncSessions.Count >= size };
    }

    /// <summary>Fetch a single sync session by id.</summary>
    public async Task<SyncSession> GetAsync(string accountId, string sessionId, CancellationToken ct = default)
    {
        ArgumentException.ThrowIfNullOrEmpty(accountId);
        ArgumentException.ThrowIfNullOrEmpty(sessionId);
        return await new Operation("GET /v2/accounts/{account_id}/sync_sessions/{session_id}", accountId, sessionId)
            .ReadAsync<SyncSession>(_transport, "id", ct).ConfigureAwait(false);
    }
}
