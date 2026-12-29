using System.Text.Json.Nodes;
using Tesote.Sdk.Errors;
using Tesote.Sdk.V1;
using Tesote.Sdk.V2;
using Xunit;
using TransactionsClient = Tesote.Sdk.V2.TransactionsClient;

namespace Tesote.Sdk.Tests;

/// <summary>Request and answer shapes of the API, as spec/v1.openapi.yaml and spec/v2.openapi.yaml have them.</summary>
public sealed class ContractTests
{
    internal const string Sync =
        "{\"added\":[{\"transaction_id\":\"t1\",\"description_2\":\"branch 7\"," +
        "\"intercompany_transfer\":{\"id\":\"i1\",\"status\":\"paired\",\"direction\":\"outgoing\"}}]," +
        "\"modified\":[],\"removed\":[],\"next_cursor\":null,\"has_more\":false," +
        "\"cursor_used\":\"c0\",\"cursor_resolved_from\":\"stored\"}";

    internal const string Transaction =
        "{\"id\":\"t1\",\"status\":\"posted\"," +
        "\"data\":{\"amount_cents\":100,\"currency\":\"VES\",\"description_2\":\"branch 7\"}," +
        "\"counterparty\":{\"name\":\"Acme\",\"external_identifier\":\"c-1\",\"email\":\"a@example.test\"}}";

    internal const string Search =
        "{\"transactions\":[" + Transaction + "],\"pagination\":" +
        "{\"page\":3,\"per_page\":25,\"total_pages\":9,\"total_count\":10000,\"total_capped\":true}}";

    private readonly ScriptedHandler _api = new();

    private V2Client Client() => new(_api.Options());

    [Fact]
    public async Task SearchSendsTheNamesTheApiReads()
    {
        _api.Answer(Search);
        using var client = Client();
        var found = await client.Transactions.SearchAsync("coffee", accountId: "a1", limit: 25, offset: 50);
        Assert.Equal(["page=3", "per_page=25", "q=coffee", "tesote_account_id=a1"],
            _api.Sent[0].Url.Query.TrimStart('?').Split('&').Order());
        Assert.Equal(10000, found.Total);
    }

    [Fact]
    public async Task SearchThrowsBeforeSending()
    {
        using var client = Client();
        var t = client.Transactions;
        foreach (var call in new Func<Task>[]
        {
            () => t.SearchAsync("x", limit: 20, offset: 30),
            () => t.SearchAsync("x", limit: 251),
            () => t.SearchAsync("x", limit: 0),
            () => t.SearchAsync("x", limit: 20, filters: new TransactionsClient.ListFilters { Page = 2 }),
            () => t.SearchAsync("x", filters: new TransactionsClient.ListFilters { TransactionsAfterId = "t1" }),
            () => t.SearchAsync("x", filters: new TransactionsClient.ListFilters { Scope = "all" }),
        })
        {
            _api.Answer(Search);
            await Assert.ThrowsAsync<ConfigException>(call);
        }
        Assert.Empty(_api.Sent);
    }

    [Theory]
    [InlineData(2, true)]
    [InlineData(1, false)]
    public async Task BulkReadsResults(int rows, bool hasMore)
    {
        _api.Answer("{\"results\":[{\"account_id\":\"a1\",\"total\":" + rows + ",\"transactions\":[" +
            string.Join(',', Enumerable.Repeat(Transaction, rows)) +
            "],\"pagination\":{\"current_page\":1,\"per_page\":2,\"total_pages\":6,\"total_count\":12}}]}");
        using var client = Client();
        var result = Assert.Single((await client.Transactions.BulkAsync(["a1"], perPage: 2)).BulkResults);
        Assert.Equal(rows, result.Transactions.Count);
        Assert.Equal(hasMore, result.Pagination.HasMore);
    }

    [Fact]
    public async Task BulkSendsLimitAndOffsetAsAPageAndIsSentAgain()
    {
        _api.Answer("{}", 503).Answer("{\"results\":[]}");
        using var client = Client();
        await client.Transactions.BulkAsync(["a1"], limit: 10, offset: 10);
        Assert.Equal(2, _api.Sent.Count);
        Assert.True(JsonNode.DeepEquals(
            JsonNode.Parse("{\"account_ids\":[\"a1\"],\"page\":2,\"per_page\":10}"), JsonNode.Parse(_api.Sent[1].Body!)));
    }

    [Theory]
    [InlineData(null)]
    [InlineData("")]
    [InlineData(" ")]
    [InlineData("now")]
    public async Task SyncWithoutItsOwnCursorIsSentOnce(string? cursor)
    {
        _api.Answer("{}", 503).Answer(Sync);
        using var client = Client();
        await Assert.ThrowsAsync<ServiceUnavailableException>(() =>
            client.Transactions.SyncAsync("a1", new TransactionsClient.SyncRequest { Cursor = cursor }));
        Assert.Single(_api.Sent);
    }

    [Fact]
    public async Task SyncWithItsOwnCursorIsSentAgainAndReturnsTheDelta()
    {
        _api.Answer("{}", 503).Answer(Sync);
        using var client = Client();
        var delta = await client.Transactions.SyncAsync("a1", new TransactionsClient.SyncRequest { Cursor = "c0" });
        Assert.Equal(2, _api.Sent.Count);
        Assert.Equal("t1", Assert.Single(delta.Added).TransactionId);
        Assert.Equal(("c0", false), (delta.CursorUsed, delta.HasMore));
    }

    [Fact]
    public async Task ThrowsOnWhatTheApiWouldIgnoreOrMiss()
    {
        using var client = Client();
        var t = client.Transactions;
        foreach (var call in new Func<Task>[]
        {
            () => t.SyncLegacyAsync(new TransactionsClient.SyncRequest { Count = 10 }),
            () => t.SyncAsync("a1", new TransactionsClient.SyncRequest
            {
                Options = new TransactionsClient.SyncOptions { IncludeRunningBalance = true },
            }),
            () => t.ExportAsync("a1", filters: new TransactionsClient.ListFilters { Page = 2 }),
            () => t.ExportAsync("a1", filters: new TransactionsClient.ListFilters { Scope = "all" }),
            () => client.Accounts.GetAsync(" "),
        })
        {
            _api.Answer(Sync);
            await Assert.ThrowsAsync<ConfigException>(call);
        }
        Assert.Empty(_api.Sent);
    }

    [Fact]
    public async Task SingleRecordsAreReadFromTheirEnvelope()
    {
        for (var i = 0; i < 2; i++)
        {
            _api.Answer("{\"account\":{\"id\":\"a1\",\"name\":\"Main\"}}").Answer("{\"transaction\":" + Transaction + "}");
        }
        using var v1 = new V1Client(_api.Options());
        Assert.Equal("Main", (await v1.Accounts.GetAsync("a1")).Name);
        Assert.Equal("t1", (await v1.Transactions.GetAsync("t1")).Id);
        using var v2 = Client();
        Assert.Equal("Main", (await v2.Accounts.GetAsync("a1")).Name);
        Assert.Equal("t1", (await v2.Transactions.GetAsync("t1")).Id);
    }

    [Fact]
    public async Task AnAnswerWithoutItsKeyThrows()
    {
        using var client = Client();
        foreach (var call in new Func<Task>[]
        {
            () => client.Transactions.BulkAsync(["a1"]),
            () => client.Transactions.GetAsync("t1"),
            () => client.Transactions.ListForAccountAsync("a1"),
            () => client.Accounts.GetAsync("a1"),
            () => client.Accounts.ListAsync(),
            () => client.SyncSessions.ListAsync("a1"),
        })
        {
            _api.Answer("{\"id\":\"a1\",\"something\":[]}");
            Assert.Equal("INVALID_RESPONSE", (await Assert.ThrowsAsync<TransportException>(call)).ErrorCode);
        }
    }

    [Fact]
    public async Task SyncSessionsReadsSessions()
    {
        _api.Answer("{\"total\":2,\"sessions\":[{\"id\":\"s1\"},{\"id\":\"s2\",\"performance\":" +
            "{\"total_duration\":90,\"complexity_score\":\"1.5\",\"sync_speed_score\":null}}]}");
        using var client = Client();
        var page = await client.SyncSessions.ListAsync("a1", limit: 2, offset: 4);
        Assert.Equal(2, page.SyncSessions.Count);
        Assert.Equal(1.5, page.SyncSessions[1].Performance!.ComplexityScore);
        Assert.Equal((2, 4, true), (page.Limit, page.Offset, page.HasMore));
    }

#pragma warning disable CS0618 // why: the removed clients are kept, and must say so
    [Fact]
    public async Task RemovedEndpointsThrowWithoutARequest()
    {
        using var client = Client();
        foreach (var call in new Func<Task>[]
        {
            () => client.TransactionOrders.ListAsync("a1"),
            () => client.TransactionOrders.GetAsync("a1", "o1"),
            () => client.TransactionOrders.CreateAsync("a1", new TransactionOrdersClient.CreateRequest()),
            () => client.TransactionOrders.SubmitAsync("a1", "o1"),
            () => client.TransactionOrders.CancelAsync("a1", "o1"),
            () => client.Batches.CreateAsync("a1", []),
            () => client.Batches.GetAsync("a1", "b1"),
            () => client.Batches.ApproveAsync("a1", "b1"),
            () => client.Batches.SubmitAsync("a1", "b1"),
            () => client.Batches.CancelAsync("a1", "b1"),
            () => client.PaymentMethods.ListAsync(),
            () => client.PaymentMethods.GetAsync("p1"),
            () => client.PaymentMethods.CreateAsync(new PaymentMethodsClient.WriteRequest()),
            () => client.PaymentMethods.UpdateAsync("p1", new PaymentMethodsClient.WriteRequest()),
            () => client.PaymentMethods.DeleteAsync("p1"),
        })
        {
            _api.Answer("{}");
            await Assert.ThrowsAsync<EndpointRemovedException>(call);
        }
        Assert.Empty(_api.Sent);
    }
#pragma warning restore CS0618
}
