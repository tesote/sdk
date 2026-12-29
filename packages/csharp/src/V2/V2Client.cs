using System;
using System.Threading.Tasks;

namespace Tesote.Sdk.V2;

/// <summary>
/// v2 client. v1 surface plus sync, sync sessions, export, bulk and search.
/// </summary>
public sealed class V2Client : IAsyncDisposable, IDisposable
{
    /// <summary>The transport instance, exposed for advanced users.</summary>
    public Transport Transport { get; }

    /// <summary>Status + whoami resource client.</summary>
    public StatusClient Status { get; }

    /// <summary>Accounts resource client (list, get, sync).</summary>
    public AccountsClient Accounts { get; }

    /// <summary>Transactions resource client (list, export, sync, bulk, search, get).</summary>
    public TransactionsClient Transactions { get; }

    /// <summary>Sync sessions resource client.</summary>
    public SyncSessionsClient SyncSessions { get; }

#pragma warning disable CS0618 // why: the client keeps the removed resources
    /// <summary>Transaction orders; the API no longer has them.</summary>
    public TransactionOrdersClient TransactionOrders { get; }

    /// <summary>Batches; the API no longer has them.</summary>
    public BatchesClient Batches { get; }

    /// <summary>Payment methods; the API no longer has them.</summary>
    public PaymentMethodsClient PaymentMethods { get; }

    /// <summary>Construct a v2 client from <see cref="ClientOptions"/>.</summary>
    public V2Client(ClientOptions options)
    {
        ArgumentNullException.ThrowIfNull(options);
        Transport = new Transport(options);
        Status = new StatusClient(Transport);
        Accounts = new AccountsClient(Transport);
        Transactions = new TransactionsClient(Transport);
        SyncSessions = new SyncSessionsClient(Transport);
        TransactionOrders = new TransactionOrdersClient();
        Batches = new BatchesClient();
        PaymentMethods = new PaymentMethodsClient();
    }
#pragma warning restore CS0618

    /// <summary>Last captured rate-limit snapshot.</summary>
    public RateLimitSnapshot LastRateLimit => Transport.LastRateLimit;

    /// <summary>Async dispose.</summary>
    public ValueTask DisposeAsync()
    {
        Dispose();
        return ValueTask.CompletedTask;
    }

    /// <summary>Dispose the underlying <see cref="Transport"/>.</summary>
    public void Dispose() => Transport.Dispose();
}
