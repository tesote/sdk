using System;
using System.Collections.Generic;
using System.Threading;
using System.Threading.Tasks;
using Tesote.Sdk.Errors;
using Tesote.Sdk.Models;

namespace Tesote.Sdk.V2;

/// <summary>Every method throws <see cref="EndpointRemovedException"/>.</summary>
[Obsolete("The API no longer has these endpoints: every method throws EndpointRemovedException.")]
public sealed class PaymentMethodsClient
{
    internal PaymentMethodsClient()
    {
    }

    /// <summary>Throws <see cref="EndpointRemovedException"/>.</summary>
    public Task<PaymentMethodListResponse> ListAsync(
        int? limit = null,
        int? offset = null,
        string? methodType = null,
        string? currency = null,
        string? counterpartyId = null,
        bool? verified = null,
        CancellationToken ct = default)
        => Task.FromException<PaymentMethodListResponse>(Removed("ListAsync"));

    /// <summary>Throws <see cref="EndpointRemovedException"/>.</summary>
    public Task<PaymentMethod> GetAsync(string id, CancellationToken ct = default)
        => Task.FromException<PaymentMethod>(Removed("GetAsync"));

    /// <summary>Counterparty stub accepted by create when no <c>counterparty_id</c> is provided.</summary>
    public sealed class CounterpartyInput
    {
        /// <summary>Counterparty display name.</summary>
        public string Name { get; set; } = string.Empty;
    }

    /// <summary>Type-specific payload for a payment method.</summary>
    public sealed class DetailsInput
    {
        /// <summary>Bank routing/clabe code.</summary>
        public string? BankCode { get; set; }
        /// <summary>Account number.</summary>
        public string? AccountNumber { get; set; }
        /// <summary>Holder full name.</summary>
        public string? HolderName { get; set; }
        /// <summary>Identification document type.</summary>
        public string? IdentificationType { get; set; }
        /// <summary>Identification document number.</summary>
        public string? IdentificationNumber { get; set; }
    }

    /// <summary>Body for POST/PATCH /v2/payment_methods.</summary>
    public sealed class WriteRequest
    {
        /// <summary>Method type (e.g. <c>bank_account</c>, <c>pago_movil</c>, <c>wire</c>).</summary>
        public string? MethodType { get; set; }
        /// <summary>ISO currency code.</summary>
        public string? Currency { get; set; }
        /// <summary>Optional human label.</summary>
        public string? Label { get; set; }
        /// <summary>Existing counterparty id; mutually exclusive with <see cref="Counterparty"/>.</summary>
        public string? CounterpartyId { get; set; }
        /// <summary>Inline counterparty stub.</summary>
        public CounterpartyInput? Counterparty { get; set; }
        /// <summary>Type-specific details payload.</summary>
        public DetailsInput? Details { get; set; }
    }

    /// <summary>Throws <see cref="EndpointRemovedException"/>.</summary>
    public Task<PaymentMethod> CreateAsync(
        WriteRequest request,
        string? idempotencyKey = null,
        CancellationToken ct = default)
        => Task.FromException<PaymentMethod>(Removed("CreateAsync"));

    /// <summary>Throws <see cref="EndpointRemovedException"/>.</summary>
    public Task<PaymentMethod> UpdateAsync(
        string id,
        WriteRequest request,
        string? idempotencyKey = null,
        CancellationToken ct = default)
        => Task.FromException<PaymentMethod>(Removed("UpdateAsync"));

    /// <summary>Throws <see cref="EndpointRemovedException"/>.</summary>
    public Task DeleteAsync(string id, string? idempotencyKey = null, CancellationToken ct = default)
        => Task.FromException(Removed("DeleteAsync"));

    private static EndpointRemovedException Removed(string method)
        => new($"PaymentMethods.{method}: the API no longer has this endpoint, and no other replaces it");
}
