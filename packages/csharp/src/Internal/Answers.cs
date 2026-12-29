using System;
using System.Collections.Generic;
using System.Linq;
using System.Text.Json.Nodes;

namespace Tesote.Sdk.Internal;

/// <summary>
/// The keys each JSON answer must have. Without one of them it is not the answer the SDK reads and
/// would look empty. A dot goes inside, into every entry of a list. bin/check_parity.py compares
/// them with the API description in spec/.
/// </summary>
internal static class Answers
{
    public static readonly IReadOnlyDictionary<string, string[]> Keys = new Dictionary<string, string[]>
    {
        ["GET /status"] = ["status"],
        ["GET /whoami"] = ["client"],
        ["GET /v1/accounts"] = ["accounts", "pagination"],
        ["GET /v1/accounts/{account_id}"] = ["account"],
        ["GET /v1/accounts/{account_id}/transactions"] = ["transactions", "pagination"],
        ["GET /v1/transactions/{transaction_id}"] = ["transaction"],
        ["GET /v2/status"] = ["status"],
        ["GET /v2/whoami"] = ["client"],
        ["GET /v2/accounts"] = ["accounts", "pagination"],
        ["GET /v2/accounts/{account_id}"] = ["account"],
        ["POST /v2/accounts/{account_id}/sync"] = ["sync_session_id"],
        ["GET /v2/accounts/{account_id}/transactions"] = ["transactions", "pagination"],
        ["POST /v2/accounts/{account_id}/transactions/sync"] = ["added", "modified", "removed", "has_more"],
        ["GET /v2/accounts/{account_id}/sync_sessions"] = ["sessions"],
        ["GET /v2/accounts/{account_id}/sync_sessions/{session_id}"] = ["id"],
        ["POST /v2/transactions/sync"] = ["added", "modified", "removed", "has_more"],
        ["POST /v2/transactions/bulk"] = ["results.account_id", "results.transactions", "results.pagination.per_page"],
        ["GET /v2/transactions/search"] = ["transactions", "pagination"],
        ["GET /v2/transactions/{transaction_id}"] = ["transaction"],
    };

    /// <summary>The first of the keys that the answer does not have, or has as null; null when it has them all.</summary>
    public static string? MissingKey(JsonNode? answer, IReadOnlyList<string> keys)
        => keys.FirstOrDefault(key => !Has(answer, key.Split('.')));

    private static bool Has(JsonNode? node, ReadOnlySpan<string> path)
    {
        if (path.IsEmpty)
        {
            return node is not null;
        }
        if (node is not JsonObject found)
        {
            return false;
        }
        var inside = found[path[0]];
        if (path.Length == 1 || inside is not JsonArray entries)
        {
            return Has(inside, path[1..]);
        }
        foreach (var entry in entries)
        {
            if (!Has(entry, path[1..]))
            {
                return false;
            }
        }
        return true;
    }
}
