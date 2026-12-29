using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Threading;
using System.Threading.Tasks;
using Tesote.Sdk.Errors;

namespace Tesote.Sdk.Internal;

/// <summary>
/// One call of the API. <see cref="Parameters"/> has every operation the SDK calls and
/// every parameter name it may send with it: bin/check_parity.py compares it with the
/// API description in spec/, and nothing else is sent.
/// </summary>
internal sealed class Operation
{
    /// <summary>What the API takes no less than one of.</summary>
    private static readonly string[] Sizes = ["per_page", "limit"];

    internal static readonly Dictionary<string, string[]> Parameters = new()
    {
        ["GET /status"] = [],
        ["GET /whoami"] = [],
        ["GET /v1/accounts"] = ["page", "per_page", "sort", "include"],
        ["GET /v1/accounts/{account_id}"] = [],
        ["GET /v1/accounts/{account_id}/transactions"] =
        [
            "start_date", "end_date", "scope", "page", "per_page",
            "transactions_after_id", "transactions_before_id",
        ],
        ["GET /v1/transactions/{transaction_id}"] = [],
        ["GET /v2/status"] = [],
        ["GET /v2/whoami"] = [],
        ["GET /v2/accounts"] = ["page", "per_page", "sort", "include"],
        ["GET /v2/accounts/{account_id}"] = [],
        ["POST /v2/accounts/{account_id}/sync"] = [],
        ["GET /v2/accounts/{account_id}/transactions"] =
        [
            "start_date", "end_date", "scope", "page", "per_page",
            "transactions_after_id", "transactions_before_id",
            "transaction_date_after", "transaction_date_before", "created_after", "updated_after",
            "amount_min", "amount_max", "amount", "status", "category_id", "counterparty_id",
            "q", "type", "reference_code", "external_service_id",
        ],
        ["GET /v2/accounts/{account_id}/transactions/export"] =
        [
            "format", "bom", "start_date", "end_date",
            "transaction_date_after", "transaction_date_before", "created_after", "updated_after",
            "amount_min", "amount_max", "amount", "status", "category_id", "counterparty_id",
            "q", "type", "reference_code", "external_service_id",
        ],
        ["POST /v2/accounts/{account_id}/transactions/sync"] = ["count", "cursor"],
        ["GET /v2/accounts/{account_id}/sync_sessions"] = ["status", "limit", "offset"],
        ["GET /v2/accounts/{account_id}/sync_sessions/{session_id}"] = [],
        ["POST /v2/transactions/sync"] = ["tesote_account_id", "count", "cursor"],
        ["POST /v2/transactions/bulk"] = ["account_ids", "page", "per_page", "start_date", "end_date"],
        ["GET /v2/transactions/search"] =
        [
            "q", "tesote_account_id", "page", "per_page", "start_date", "end_date",
            "transaction_date_after", "transaction_date_before", "created_after", "updated_after",
            "amount_min", "amount_max", "amount", "status", "category_id", "counterparty_id",
            "type", "reference_code", "external_service_id",
        ],
        ["GET /v2/transactions/{transaction_id}"] = [],
    };

    private readonly string _name;
    private readonly RequestOptions _options;

    /// <param name="name">A key of <see cref="Parameters"/>.</param>
    /// <param name="ids">Values of the path placeholders, in order.</param>
    public Operation(string name, params string[] ids)
    {
        _name = name;
        var space = name.IndexOf(' ', StringComparison.Ordinal);
        var path = name[(space + 1)..];
        foreach (var id in ids)
        {
            if (string.IsNullOrWhiteSpace(id))
            {
                throw new ConfigException($"{name} needs an id that is not blank");
            }
            var open = path.IndexOf('{', StringComparison.Ordinal);
            var close = path.IndexOf('}', open);
            path = path[..open] + Uri.EscapeDataString(id) + path[(close + 1)..];
        }
        _options = new RequestOptions
        {
            Method = name[..space],
            Path = path,
            RequiredKeys = Answers.Keys.GetValueOrDefault(name, []),
        };
    }

    public Params Params { get; init; } = new();

    public TimeSpan? CacheTtl { init => _options.CacheTtl = value; }

    public string? IdempotencyKey { init => _options.IdempotencyKey = value; }

    public bool RetrySafe { init => _options.RetrySafe = value; }

    /// <summary>Sends and reads the whole answer.</summary>
    public async Task<T> ReadAsync<T>(Transport transport, CancellationToken ct)
        => Convert<T>((await transport.RequestAsync(Prepare(), ct).ConfigureAwait(false))!);

    /// <summary>Sends and reads the object the answer has under <paramref name="key"/>.</summary>
    public async Task<T> ReadFromAsync<T>(Transport transport, string key, CancellationToken ct)
        => Convert<T>((await transport.RequestAsync(Prepare(), ct).ConfigureAwait(false))![key]!);

    /// <summary>Sends and returns the body as it came.</summary>
    public Task<RawResponse> DownloadAsync(Transport transport, CancellationToken ct)
        => transport.RequestRawAsync(Prepare(), ct);

    private RequestOptions Prepare()
    {
        var unknown = Params.Values.Keys.Except(Parameters[_name]).ToList();
        if (unknown.Count > 0)
        {
            throw new ConfigException($"{_name} has no parameter {string.Join(", ", unknown)}; the API would ignore it");
        }
        foreach (var size in Sizes)
        {
            if (Params.Values.GetValueOrDefault(size) is < 1)
            {
                throw new ConfigException($"{size} must be 1 or more");
            }
        }
        if (_options.Method == "GET")
        {
            _options.Query = Params.Values.ToDictionary(kv => kv.Key, kv => QueryText(kv.Value));
            return _options;
        }
        _options.Body = Json.SerializeToUtf8Bytes(Params.Values);
        _options.BodyShape = _options.Body.Length + " bytes";
        return _options;
    }

    private static string QueryText(object value) => value switch
    {
        // why: .NET writes True and False; the API reads the lower-case words.
        bool flag => flag ? "true" : "false",
        _ => System.Convert.ToString(value, CultureInfo.InvariantCulture)!,
    };

    private T Convert<T>(JsonNode node)
    {
        try
        {
            return Json.Deserialize<T>(node);
        }
        catch (JsonException ex)
        {
            throw new TransportException(
                $"{_name} answered with a {typeof(T).Name} that cannot be read",
                TransportException.InvalidResponse, 0, null, null, null, null, null, 0, ex);
        }
    }
}
