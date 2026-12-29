using System.Threading;
using System.Threading.Tasks;
using Tesote.Sdk.Internal;
using Tesote.Sdk.Models;

namespace Tesote.Sdk.V2;

/// <summary>v2 status + whoami endpoints.</summary>
public sealed class StatusClient
{
    private readonly Transport _transport;

    internal StatusClient(Transport transport)
    {
        _transport = transport;
    }

    /// <summary>Public status check.</summary>
    public Task<StatusResponse> GetAsync(CancellationToken ct = default)
        => new Operation("GET /v2/status").ReadAsync<StatusResponse>(_transport, "status", ct);

    /// <summary>Identifies the bearer-token holder.</summary>
    public Task<WhoamiResponse> WhoamiAsync(CancellationToken ct = default)
        => new Operation("GET /v2/whoami").ReadAsync<WhoamiResponse>(_transport, "client", ct);
}
