using Tesote.Sdk.Errors;
using Tesote.Sdk.Models;
using Tesote.Sdk.V2;
using Xunit;

namespace Tesote.Sdk.Tests;

/// <summary>Every field the API sends and every filter it reads has a place in the SDK.</summary>
public sealed class FieldsTests
{
    private readonly ScriptedHandler _api = new();

    private TransactionsClient Transactions => new V2Client(_api.Options()).Transactions;

    [Fact]
    public async Task Search()
    {
        _api.Answer(ContractTests.Search);
        var found = await Transactions.SearchAsync(null, filters: new TransactionsClient.ListFilters { ExternalServiceId = "R1" });
        Assert.Equal("?external_service_id=R1", _api.Sent[0].Url.Query);
        Assert.Equal(new SearchPagination(3, 25, 9, 10000, true), found.Pagination);
        var transaction = found.Transactions[0];
        Assert.Equal("branch 7", transaction.Data.Description2);
        Assert.Equal(("c-1", "a@example.test"), (transaction.Counterparty!.ExternalIdentifier, transaction.Counterparty.Email));
        await Assert.ThrowsAsync<ArgumentException>(() => Transactions.SearchAsync(""));
    }

    [Fact]
    public async Task List()
    {
        _api.Answer("{\"total\":10000,\"total_capped\":true,\"transactions\":[],\"pagination\":{\"has_more\":false,\"total_count\":0,\"total_pages\":0}}");
        Assert.True((await Transactions.ListForAccountAsync("a1")).TotalCapped);
    }

    [Fact]
    public async Task Bulk()
    {
        _api.Answer("{\"results\":[{\"account_id\":\"a1\",\"total\":1,\"transactions\":[" + ContractTests.Transaction + "]," +
            "\"pagination\":{\"current_page\":1,\"per_page\":2,\"total_pages\":6,\"total_count\":12}}]}");
        var answer = await Transactions.BulkAsync(new TransactionsClient.BulkRequest { AccountIds = ["a1"], StartDate = "2026-01-01" });
        Assert.Equal("{\"account_ids\":[\"a1\"],\"start_date\":\"2026-01-01\"}", _api.Sent[0].Body);
        Assert.Equal((1, 6), (answer.BulkResults[0].Total, answer.BulkResults[0].Pagination.TotalPages));
    }

    [Fact]
    public async Task Sync()
    {
        _api.Answer(ContractTests.Sync);
        var request = new TransactionsClient.SyncRequest { AccountId = "a1", Cursor = "c0" };
        var page = await Transactions.SyncLegacyAsync(request);
        Assert.Equal("{\"cursor\":\"c0\",\"tesote_account_id\":\"a1\"}", _api.Sent[0].Body);
        Assert.Equal(("c0", "stored"), (page.CursorUsed, page.CursorResolvedFrom));
        Assert.Equal(("branch 7", "outgoing"), (page.Added[0].Description2, page.Added[0].IntercompanyTransfer!.Direction));
        await Assert.ThrowsAsync<ConfigException>(() => Transactions.SyncAsync("a2", request));
    }

    [Fact]
    public async Task AccountSyncAndSessions()
    {
        _api.Answer("{\"sync_session_id\":\"s1\",\"balance_sync\":{\"status\":\"started\"}}").Answer("{\"total\":1,\"sessions\":[{\"id\":\"s1\"}]}");
        using var client = new V2Client(_api.Options());
        Assert.Equal(new BalanceSync("started"), (await client.Accounts.SyncAsync("a1")).BalanceSync);
        Assert.Equal(1, (await client.SyncSessions.ListAsync("a1")).Total);
    }

    [Fact]
    public async Task Export()
    {
        _api.Answer("id");
        var filters = new TransactionsClient.ListFilters { AmountMin = 1.5m };
        await Transactions.ExportAsync("a1", new TransactionsClient.ExportRequest { Bom = true, Filters = filters });
        Assert.Equal("?amount_min=1.5&format=csv&bom=true", _api.Sent[0].Url.Query);
    }

    [Fact]
    public async Task RetrySafeSendsAPostAgain()
    {
        _api.Answer("{}", 503).Answer("{\"ok\":true}");
        using var t = new Transport(_api.Options());
        Assert.NotNull(await t.RequestAsync(new RequestOptions { Method = "POST", Path = "/v2/transactions/bulk", RetrySafe = true }));
    }
}
