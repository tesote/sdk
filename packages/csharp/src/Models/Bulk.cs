using System.Collections.Generic;
using System.Text.Json.Serialization;

namespace Tesote.Sdk.Models;

/// <summary>Per-account result of a POST /v2/transactions/bulk request.</summary>
public sealed record BulkResult(
    [property: JsonPropertyName("account_id")] string AccountId,
    [property: JsonPropertyName("transactions")] IReadOnlyList<Transaction> Transactions,
    [property: JsonPropertyName("pagination")] CursorPagination Pagination)
{
    /// <summary>Transactions on this page; <c>Pagination.TotalCount</c> counts all of them.</summary>
    [JsonPropertyName("total")]
    public int Total { get; init; }
}

/// <summary>Response envelope for POST /v2/transactions/bulk.</summary>
public sealed record BulkResponse(
    [property: JsonPropertyName("results")] IReadOnlyList<BulkResult> BulkResults)
{
    // The name of earlier versions: still read, never written.
    [JsonInclude, JsonPropertyName("bulk_results"), JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    private IReadOnlyList<BulkResult>? EarlierName
    {
        get => null;
        init => BulkResults = value!;
    }
}

/// <summary>Response envelope for GET /v2/transactions/search.</summary>
public sealed record SearchResult(
    [property: JsonPropertyName("transactions")] IReadOnlyList<Transaction> Transactions,
    [property: JsonPropertyName("total")] int Total)
{
    /// <summary>Pagination of the search; <see cref="Total"/> is its <c>TotalCount</c>.</summary>
    [JsonPropertyName("pagination")]
    public SearchPagination? Pagination { get; init; }
}

/// <summary>Pagination of a search. With <c>TotalCapped</c> there are more matches than <c>TotalCount</c>.</summary>
public sealed record SearchPagination(
    [property: JsonPropertyName("page")] int Page,
    [property: JsonPropertyName("per_page")] int PerPage,
    [property: JsonPropertyName("total_pages")] int TotalPages,
    [property: JsonPropertyName("total_count")] int TotalCount,
    [property: JsonPropertyName("total_capped")] bool TotalCapped);
