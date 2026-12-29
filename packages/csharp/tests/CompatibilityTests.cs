using System.Text.Json;
using Tesote.Sdk.Errors;
using Tesote.Sdk.Models;
using Xunit;

namespace Tesote.Sdk.Tests;

/// <summary>What version 0.2.0 took, the SDK still takes.</summary>
public sealed class CompatibilityTests
{
    [Fact]
    public void TheModelsReadTheNamesOfEarlierVersions()
    {
        var bulk = JsonSerializer.Deserialize<BulkResponse>("{\"bulk_results\":[{\"account_id\":\"a1\"}]}");
        Assert.Equal("a1", bulk!.BulkResults[0].AccountId);
        var page = JsonSerializer.Deserialize<SyncSessionListResponse>(
            "{\"sync_sessions\":[{\"id\":\"s1\"}],\"limit\":1,\"offset\":3,\"has_more\":false}");
        Assert.Equal("s1", page!.SyncSessions[0].Id);
        Assert.False(page.HasMore);
        var found = JsonSerializer.Deserialize<SearchResult>("{\"transactions\":[],\"total\":4}");
        Assert.Equal(4, found!.Total);
        Assert.Null(found.Pagination);
    }

    [Fact]
    public void TheModelsWriteOneNameOnly()
    {
        Assert.Equal("{\"results\":[]}", JsonSerializer.Serialize(new BulkResponse([])));
        Assert.DoesNotContain("sync_sessions", JsonSerializer.Serialize(new SyncSessionListResponse([], 1, 0, false)), StringComparison.Ordinal);
    }

    [Theory]
    [InlineData("FORBIDDEN_ACCOUNT_SCOPE", typeof(ForbiddenAccountScopeException))]
    [InlineData("FORBIDDEN_ACTION_SCOPE", typeof(ForbiddenActionScopeException))]
    public void ARefusedScopeIsStillAnApiException(string code, Type type)
    {
        ApiException error = ErrorDispatcher.Dispatch("m", code, 403, null, null, null, null, null, 1, null);
        Assert.IsType(type, error);
    }
}
