using System;
using System.Collections.Generic;
using System.Threading;
using System.Threading.Tasks;
using Tesote.Sdk.Errors;
using Tesote.Sdk.Models;

namespace Tesote.Sdk.V2;

/// <summary>Every method throws <see cref="EndpointRemovedException"/>.</summary>
[Obsolete("The API no longer has these endpoints: every method throws EndpointRemovedException.")]
public sealed class TransactionOrdersClient
{
    internal TransactionOrdersClient()
    {
    }

    /// <summary>Throws <see cref="EndpointRemovedException"/>.</summary>
    public Task<TransactionOrderListResponse> ListAsync(
        string accountId,
        int? limit = null,
        int? offset = null,
        string? status = null,
        string? createdAfter = null,
        string? createdBefore = null,
        string? batchId = null,
        CancellationToken ct = default)
        => Task.FromException<TransactionOrderListResponse>(Removed("ListAsync"));

    /// <summary>Throws <see cref="EndpointRemovedException"/>.</summary>
    public Task<TransactionOrder> GetAsync(string accountId, string orderId, CancellationToken ct = default)
        => Task.FromException<TransactionOrder>(Removed("GetAsync"));

    /// <summary>Request body for POST /v2/.../transaction_orders.</summary>
    public sealed class CreateRequest
    {
        /// <summary>Existing payment-method id, or null when supplying a beneficiary.</summary>
        public string? DestinationPaymentMethodId { get; set; }
        /// <summary>Inline beneficiary; mutually exclusive with <see cref="DestinationPaymentMethodId"/>.</summary>
        public Beneficiary? Beneficiary { get; set; }
        /// <summary>Order amount as a decimal string.</summary>
        public string Amount { get; set; } = "0";
        /// <summary>ISO currency code, e.g. <c>VES</c>.</summary>
        public string Currency { get; set; } = "VES";
        /// <summary>Free-text description.</summary>
        public string Description { get; set; } = string.Empty;
        /// <summary>Optional ISO8601 schedule timestamp.</summary>
        public string? ScheduledFor { get; set; }
        /// <summary>Server-side idempotency key (separate from the transport idempotency header).</summary>
        public string? IdempotencyKey { get; set; }
        /// <summary>Optional metadata bag.</summary>
        public IDictionary<string, object?>? Metadata { get; set; }
    }

    /// <summary>Throws <see cref="EndpointRemovedException"/>.</summary>
    public Task<TransactionOrder> CreateAsync(
        string accountId,
        CreateRequest request,
        string? idempotencyKey = null,
        CancellationToken ct = default)
        => Task.FromException<TransactionOrder>(Removed("CreateAsync"));

    /// <summary>Throws <see cref="EndpointRemovedException"/>.</summary>
    public Task<TransactionOrder> SubmitAsync(
        string accountId,
        string orderId,
        string? token = null,
        string? idempotencyKey = null,
        CancellationToken ct = default)
        => Task.FromException<TransactionOrder>(Removed("SubmitAsync"));

    /// <summary>Throws <see cref="EndpointRemovedException"/>.</summary>
    public Task<TransactionOrder> CancelAsync(
        string accountId,
        string orderId,
        string? idempotencyKey = null,
        CancellationToken ct = default)
        => Task.FromException<TransactionOrder>(Removed("CancelAsync"));

    private static EndpointRemovedException Removed(string method)
        => new($"TransactionOrders.{method}: the API no longer has this endpoint, and no other replaces it");
}
