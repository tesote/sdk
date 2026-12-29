using System;
using System.Collections.Generic;
using System.Linq;
using System.Text.Json;
using System.Text.Json.Nodes;

namespace Tesote.Sdk.Internal;

/// <summary>
/// The keys each JSON answer must have. Without one of them it is not the answer the SDK reads and
/// would look empty. How a key says what its value is, is written at
/// <see cref="RequestOptions.RequiredKeys"/>. bin/check_parity.py compares them with the API
/// description in spec/.
/// </summary>
internal static class Answers
{
    public static readonly IReadOnlyDictionary<string, string[]> Keys = new Dictionary<string, string[]>
    {
        ["GET /status"] = ["status"],
        ["GET /whoami"] = ["client{}"],
        ["GET /v1/accounts"] = ["accounts[]", "pagination.total_pages"],
        ["GET /v1/accounts/{account_id}"] = ["account{}"],
        ["GET /v1/accounts/{account_id}/transactions"] = ["transactions[]", "pagination.has_more"],
        ["GET /v1/transactions/{transaction_id}"] = ["transaction{}"],
        ["GET /v2/status"] = ["status"],
        ["GET /v2/whoami"] = ["client{}"],
        ["GET /v2/accounts"] = ["accounts[]", "pagination.total_pages"],
        ["GET /v2/accounts/{account_id}"] = ["account{}"],
        ["POST /v2/accounts/{account_id}/sync"] = ["sync_session_id"],
        ["GET /v2/accounts/{account_id}/transactions"] = ["transactions[]", "pagination.has_more"],
        ["POST /v2/accounts/{account_id}/transactions/sync"] = ["added[]", "modified[]", "removed[]", "has_more"],
        ["GET /v2/accounts/{account_id}/sync_sessions"] = ["sessions[]"],
        ["GET /v2/accounts/{account_id}/sync_sessions/{session_id}"] = ["id"],
        ["POST /v2/transactions/sync"] = ["added[]", "modified[]", "removed[]", "has_more"],
        ["POST /v2/transactions/bulk"] = ["results[].account_id", "results[].transactions[]", "results[].pagination.per_page#"],
        ["GET /v2/transactions/search"] = ["transactions[]", "pagination.total_count"],
        ["GET /v2/transactions/{transaction_id}"] = ["transaction{}"],
    };

    /// <summary>
    /// The first of the keys that the answer does not have, or has as something else; null when it has them all.
    /// </summary>
    public static string? MissingKey(JsonNode? answer, IReadOnlyList<string> keys)
        => keys.FirstOrDefault(key => !Has(answer, key.Split('.')));

    private static bool Has(JsonNode? answer, string[] path)
    {
        if (answer is not JsonObject found)
        {
            return false;
        }
        var key = path[0];
        var rest = path[1..];
        var value = found[key.TrimEnd('[', ']', '{', '}', '#')];
        return key[^1] switch
        {
            ']' => value is JsonArray entries && entries.All(entry => rest.Length == 0 ? entry is JsonObject : Has(entry, rest)),
            '}' => value is JsonObject,
            '#' => value?.GetValueKind() == JsonValueKind.Number && value.GetValue<double>() >= 1,
            _ => rest.Length == 0 ? value is not null : Has(value, rest),
        };
    }
}
