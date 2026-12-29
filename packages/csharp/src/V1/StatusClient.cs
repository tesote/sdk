using System.Threading;
using System.Threading.Tasks;
using Tesote.Sdk.Internal;
using Tesote.Sdk.Models;

namespace Tesote.Sdk.V1;

/// <summary>v1 status + whoami endpoints (cross-version: <c>/status</c> and <c>/whoami</c>).</summary>
public sealed class StatusClient
{
    private readonly Transport _transport;

    internal StatusClient(Transport transport)
    {
        _transport = transport;
    }

    /// <summary>Public status check. Auth not required server-side, but the SDK sends the bearer anyway.</summary>
    public Task<StatusResponse> GetAsync(CancellationToken ct = default)
        => new Operation("GET /status").ReadAsync<StatusResponse>(_transport, "status", ct);

    /// <summary>Identifies the bearer-token holder (workspace or user).</summary>
    public Task<WhoamiResponse> WhoamiAsync(CancellationToken ct = default)
        => new Operation("GET /whoami").ReadAsync<WhoamiResponse>(_transport, "client", ct);
}
