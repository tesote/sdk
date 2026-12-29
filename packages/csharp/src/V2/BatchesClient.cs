using System;
using System.Collections.Generic;
using System.Threading;
using System.Threading.Tasks;
using Tesote.Sdk.Errors;
using Tesote.Sdk.Models;

namespace Tesote.Sdk.V2;

/// <summary>Every method throws <see cref="EndpointRemovedException"/>.</summary>
[Obsolete("The API no longer has these endpoints: every method throws EndpointRemovedException.")]
public sealed class BatchesClient
{
    internal BatchesClient()
    {
    }

    /// <summary>Single order entry inside a batch create payload.</summary>
    public sealed class BatchOrderInput
    {
        /// <summary>Existing payment-method id (null when supplying a beneficiary).</summary>
        public string? DestinationPaymentMethodId { get; set; }
        /// <summary>Inline beneficiary; mutually exclusive with the payment-method id.</summary>
        public Beneficiary? Beneficiary { get; set; }
        /// <summary>Order amount as a decimal string.</summary>
        public string Amount { get; set; } = "0";
        /// <summary>ISO currency code.</summary>
        public string Currency { get; set; } = "VES";
        /// <summary>Free-text description.</summary>
        public string Description { get; set; } = string.Empty;
        /// <summary>Optional schedule.</summary>
        public string? ScheduledFor { get; set; }
        /// <summary>Optional metadata bag.</summary>
        public IDictionary<string, object?>? Metadata { get; set; }
    }

    /// <summary>Throws <see cref="EndpointRemovedException"/>.</summary>
    public Task<BatchCreateResponse> CreateAsync(
        string accountId,
        IReadOnlyList<BatchOrderInput> orders,
        string? idempotencyKey = null,
        CancellationToken ct = default)
        => Task.FromException<BatchCreateResponse>(Removed("CreateAsync"));

    /// <summary>Throws <see cref="EndpointRemovedException"/>.</summary>
    public Task<BatchSummary> GetAsync(string accountId, string batchId, CancellationToken ct = default)
        => Task.FromException<BatchSummary>(Removed("GetAsync"));

    /// <summary>Throws <see cref="EndpointRemovedException"/>.</summary>
    public Task<BatchApproveResponse> ApproveAsync(
        string accountId,
        string batchId,
        string? idempotencyKey = null,
        CancellationToken ct = default)
        => Task.FromException<BatchApproveResponse>(Removed("ApproveAsync"));

    /// <summary>Throws <see cref="EndpointRemovedException"/>.</summary>
    public Task<BatchSubmitResponse> SubmitAsync(
        string accountId,
        string batchId,
        string? token = null,
        string? idempotencyKey = null,
        CancellationToken ct = default)
        => Task.FromException<BatchSubmitResponse>(Removed("SubmitAsync"));

    /// <summary>Throws <see cref="EndpointRemovedException"/>.</summary>
    public Task<BatchCancelResponse> CancelAsync(
        string accountId,
        string batchId,
        string? idempotencyKey = null,
        CancellationToken ct = default)
        => Task.FromException<BatchCancelResponse>(Removed("CancelAsync"));

    private static EndpointRemovedException Removed(string method)
        => new($"Batches.{method}: the API no longer has this endpoint, and no other replaces it");
}
