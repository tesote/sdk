using System.Reflection;
using System.Text.Json.Nodes;
using System.Text.RegularExpressions;
using Tesote.Sdk.Internal;
using Tesote.Sdk.V1;
using Tesote.Sdk.V2;
using Xunit;
using TransactionsClient = Tesote.Sdk.V2.TransactionsClient;

namespace Tesote.Sdk.Tests;

/// <summary>Every option of every method reaches the wire under its name, and nothing else does.</summary>
public sealed class OptionsTests
{
    private const string AnyAnswer =
        "{\"accounts\":[],\"transactions\":[],\"pagination\":{\"has_more\":false,\"total_count\":0,\"total_pages\":0},\"sessions\":[],\"results\":[]," +
        "\"added\":[],\"modified\":[],\"removed\":[],\"has_more\":false,\"sync_session_id\":\"s1\"}";

    // Second names of page and perPage, what the API does not read, and what an export and a search refuse.
    private static readonly string[] Pair = ["limit", "offset", "Options"];
    private static readonly string[] Cursors = ["limit", "offset", "Scope", "TransactionsAfterId", "TransactionsBeforeId"];
    private static readonly string[] Pages = ["Page", "PerPage", "Scope", "TransactionsAfterId", "TransactionsBeforeId"];

    private readonly ScriptedHandler _api = new();

    public static TheoryData<string> Operations()
    {
        var found = new TheoryData<string>();
        foreach (var (operation, names) in Operation.Parameters)
        {
            if (names.Length > 0 || operation == "POST /v2/accounts/{account_id}/sync")
            {
                found.Add(operation);
            }
        }
        return found;
    }

    [Theory]
    [MemberData(nameof(Operations))]
    public async Task EveryOptionIsSentUnderItsName(string operation)
    {
        using var v1 = new V1Client(_api.Options());
        using var v2 = new V2Client(_api.Options());
        _api.Answer(AnyAnswer);
        await (operation switch
        {
            "GET /v1/accounts" => Call(v1.Accounts, "ListAsync", []),
            "GET /v1/accounts/{account_id}/transactions" => Call(v1.Transactions, "ListForAccountAsync", []),
            "GET /v2/accounts" => Call(v2.Accounts, "ListAsync", []),
            "POST /v2/accounts/{account_id}/sync" => Call(v2.Accounts, "SyncAsync", []),
            "GET /v2/accounts/{account_id}/transactions" => Call(v2.Transactions, "ListForAccountAsync", []),
            "GET /v2/accounts/{account_id}/transactions/export" =>
                Call(v2.Transactions, "ExportAsync", Pages, typeof(TransactionsClient.ExportRequest)),
            "POST /v2/accounts/{account_id}/transactions/sync" => Call(v2.Transactions, "SyncAsync", Pair),
            "GET /v2/accounts/{account_id}/sync_sessions" => Call(v2.SyncSessions, "ListAsync", []),
            "POST /v2/transactions/sync" => Call(v2.Transactions, "SyncLegacyAsync", Pair),
            "POST /v2/transactions/bulk" =>
                Call(v2.Transactions, "BulkAsync", Pair, typeof(TransactionsClient.BulkRequest)),
            "GET /v2/transactions/search" => Call(v2.Transactions, "SearchAsync", Cursors),
            _ => throw new InvalidOperationException(operation + " has parameters and no call here"),
        });
        var request = Assert.Single(_api.Sent);
        var wire = request.Method == "GET"
            ? request.Url.Query.TrimStart('?').Split('&').Select(pair => pair.Split('=')).ToDictionary(p => p[0], p => p[1])
            : JsonNode.Parse(request.Body!)!.AsObject().ToDictionary(p => p.Key, p => p.Value!.ToString());
        Assert.Equal(Operation.Parameters[operation].Order(), wire.Keys.Order());
        foreach (var (name, value) in wire)
        {
            // why: the first argument of a search is q, and is called query
            if (Regex.IsMatch(value, "^[a-z][a-z_]+$") && value is not ("true" or "query"))
            {
                Assert.Equal(name.Replace("tesote_", "", StringComparison.Ordinal), value);
            }
        }
    }

    /// <summary>Calls the method with every argument it has, so that one that is added later is sent too.</summary>
    private static Task Call(object client, string method, string[] without, Type? overload = null)
    {
        var found = client.GetType().GetMethods()
            .Single(m => m.Name == method && (overload is null || m.GetParameters().Any(p => p.ParameterType == overload)));
        var arguments = found.GetParameters().Select(p => without.Contains(p.Name) ? null : Value(p.Name!, p.ParameterType, without));
        return (Task)found.Invoke(client, arguments.ToArray())!;
    }

    /// <summary>A text is its own name on the wire, a number is 1.</summary>
    private static object Value(string name, Type type, string[] without)
    {
        type = Nullable.GetUnderlyingType(type) ?? type;
        if (type == typeof(string))
        {
            // why: a search has its text as an argument and as a filter; both are q
            return name == "query" ? "q" : Regex.Replace(name, "(?<!^)([A-Z])", "_$1").ToLowerInvariant();
        }
        if (type == typeof(IReadOnlyList<string>))
        {
            return new[] { "a1" };
        }
        if (type.IsValueType)
        {
            return type == typeof(CancellationToken) ? CancellationToken.None : Convert.ChangeType(1, type, null);
        }
        var options = Activator.CreateInstance(type)!;
        foreach (var property in type.GetProperties(BindingFlags.Public | BindingFlags.Instance))
        {
            if (!without.Contains(property.Name))
            {
                property.SetValue(options, Value(property.Name, property.PropertyType, without));
            }
        }
        return options;
    }
}
