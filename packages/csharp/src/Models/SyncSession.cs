using System.Collections.Generic;
using System.Text.Json.Serialization;

namespace Tesote.Sdk.Models;

/// <summary>Failure information attached to a failed <see cref="SyncSession"/>.</summary>
public sealed record SyncSessionError(
    [property: JsonPropertyName("type")] string Type,
    [property: JsonPropertyName("message")] string Message);

/// <summary>Performance metrics for a completed <see cref="SyncSession"/>.</summary>
[JsonNumberHandling(JsonNumberHandling.AllowReadingFromString)] // why: the API sends the scores as text
public sealed record SyncSessionPerformance(
    [property: JsonPropertyName("total_duration")] double? TotalDuration,
    [property: JsonPropertyName("complexity_score")] double? ComplexityScore,
    [property: JsonPropertyName("sync_speed_score")] double? SyncSpeedScore);

/// <summary>Bank-sync session record. The API sends <c>AccountsCount</c> only for a single session; it is 0 in a list.</summary>
public sealed record SyncSession(
    [property: JsonPropertyName("id")] string Id,
    [property: JsonPropertyName("status")] string Status,
    [property: JsonPropertyName("started_at")] string StartedAt,
    [property: JsonPropertyName("completed_at")] string? CompletedAt,
    [property: JsonPropertyName("transactions_synced")] int TransactionsSynced,
    [property: JsonPropertyName("accounts_count")] int AccountsCount,
    [property: JsonPropertyName("error")] SyncSessionError? Error,
    [property: JsonPropertyName("performance")] SyncSessionPerformance? Performance);

/// <summary>Acceptance envelope for POST /v2/accounts/{id}/sync.</summary>
public sealed record SyncStartResponse(
    [property: JsonPropertyName("message")] string Message,
    [property: JsonPropertyName("sync_session_id")] string SyncSessionId,
    [property: JsonPropertyName("status")] string Status,
    [property: JsonPropertyName("started_at")] string StartedAt)
{
    /// <summary>The balance update the sync asked the bank for; null when it asked for none.</summary>
    [JsonPropertyName("balance_sync")]
    public BalanceSync? BalanceSync { get; init; }
}

/// <summary>The balance update of an account sync: <c>started</c>, <c>in_progress</c> or <c>unavailable</c>.</summary>
public sealed record BalanceSync(
    [property: JsonPropertyName("status")] string Status);

/// <summary>
/// One page of GET /v2/accounts/{id}/sync_sessions. <c>Limit</c> and <c>Offset</c> are the ones of the request,
/// and <c>HasMore</c> is true when the page is full.
/// </summary>
public sealed record SyncSessionListResponse(
    [property: JsonPropertyName("sessions")] IReadOnlyList<SyncSession> SyncSessions,
    [property: JsonPropertyName("limit")] int Limit,
    [property: JsonPropertyName("offset")] int Offset,
    [property: JsonPropertyName("has_more")] bool HasMore)
{
    /// <summary>Number of sessions on this page.</summary>
    [JsonPropertyName("total")]
    public int Total { get; init; }

    // The name of earlier versions: still read, never written.
    [JsonInclude, JsonPropertyName("sync_sessions"), JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    private IReadOnlyList<SyncSession>? EarlierName
    {
        get => null;
        init => SyncSessions = value!;
    }
}
