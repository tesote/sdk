using Tesote.Sdk.Errors;
using Tesote.Sdk.Internal;
using Tesote.Sdk.V1;
using Tesote.Sdk.V2;
using Xunit;
using TransactionsClient = Tesote.Sdk.V2.TransactionsClient;

namespace Tesote.Sdk.Tests;

/// <summary>What the transport sends again, what it caches, and which answers it refuses.</summary>
public sealed class TransportSafetyTests
{
    private readonly ScriptedHandler _api = new();

    private static RequestOptions Post() => new() { Method = "POST", Path = "/v2/accounts/a1/sync", IdempotencyKey = "mine" };

    [Theory]
    [InlineData(502)]
    [InlineData(503)]
    [InlineData(504)]
    public async Task PostIsSentOnce(int status)
    {
        _api.Answer("{}", status).Answer("{}");
        using var t = new Transport(_api.Options());
        await Assert.ThrowsAnyAsync<ApiException>(() => t.RequestAsync(Post()));
        Assert.Single(_api.Sent);
    }

    [Fact]
    public async Task PostIsSentOnceWhenItsAnswerIsLost()
    {
        foreach (var lost in new Exception[] { new HttpRequestException("reset"), new IOException("reset"), new TaskCanceledException() })
        {
            var api = new ScriptedHandler().Then(() => throw lost).Answer("{}");
            using var t = new Transport(api.Options());
            await Assert.ThrowsAnyAsync<TransportException>(() => t.RequestAsync(Post()));
            Assert.Single(api.Sent);
        }
    }

    [Theory]
    [InlineData("HEAD", 2)]
    [InlineData("head", 2)]
    [InlineData("post", 1)]
    [InlineData("PROPPATCH", 1)]
    [InlineData("OPTIONS", 1)]
    public async Task OnlyAReadIsSentAgainUnasked(string method, int times)
    {
        _api.Answer(string.Empty, 503).Answer(string.Empty);
        using var t = new Transport(_api.Options());
        var error = await Record.ExceptionAsync(() => t.RequestAsync(new RequestOptions { Method = method, Path = "/v2/accounts" }));
        Assert.Equal(times == 1, error is ServiceUnavailableException);
        Assert.Equal(times, _api.Sent.Count);
    }

    [Theory]
    [InlineData(0)]
    [InlineData(-1)]
    public void NoAttemptAtAllIsRefused(int attempts)
    {
        Assert.Throws<ConfigException>(() => new RetryPolicy(attempts, TimeSpan.Zero, TimeSpan.Zero, true));
        Assert.Throws<ConfigException>(() => RetryPolicy.Defaults with { MaxAttempts = attempts });
    }

    [Theory]
    [InlineData(0)]
    [InlineData(-1)]
    public async Task APageSizeBelowOneIsRefusedBeforeAnythingIsSent(int size)
    {
        using var v1 = new V1Client(_api.Options());
        using var v2 = new V2Client(_api.Options());
        var filters = new TransactionsClient.ListFilters { PerPage = size };
        foreach (var call in new Func<Task>[]
        {
            () => v2.SyncSessions.ListAsync("a1", limit: size),
            () => v2.Transactions.ListForAccountAsync("a1", filters),
            () => v2.Transactions.SearchAsync("x", filters: filters),
            () => v2.Transactions.SearchAsync("x", limit: size),
            () => v2.Transactions.BulkAsync(["a1"], perPage: size),
            () => v1.Accounts.ListAsync(perPage: size),
        })
        {
            await Assert.ThrowsAsync<ConfigException>(call);
        }
        Assert.Empty(_api.Sent);
    }

    [Fact]
    public async Task ASearchCannotHaveOneNameWithTwoValues()
    {
        using var client = new V2Client(_api.Options());
        var filters = new TransactionsClient.ListFilters { Q = "b" };
        await Assert.ThrowsAsync<ConfigException>(() => client.Transactions.SearchAsync("a", filters: filters));
        Assert.Empty(_api.Sent);
    }

    [Fact]
    public async Task PostIsSentAgainAfter429()
    {
        _api.Answer("{\"error_code\":\"RATE_LIMIT_EXCEEDED\"}", 429).Answer("{\"ok\":true}");
        using var t = new Transport(_api.Options());
        Assert.NotNull(await t.RequestAsync(Post()));
    }

    [Theory]
    [InlineData("QUERY_TIMEOUT", 503)]
    [InlineData("SYNC_RATE_LIMIT_EXCEEDED", 429)]
    public async Task TheseCodesAreNeverRepeated(string code, int status)
    {
        _api.Answer("{\"error_code\":\"" + code + "\"}", status).Answer("{}");
        using var t = new Transport(_api.Options());
        var ex = await Assert.ThrowsAnyAsync<ApiException>(() => t.RequestAsync(RequestOptions.Get("/v2/transactions/search")));
        Assert.Equal(code, ex.ErrorCode);
        Assert.Single(_api.Sent);
    }

    [Fact]
    public async Task TheTimeoutCoversTheBody()
    {
        _api.Then(() => new HttpResponseMessage { Content = new StreamContent(new StalledStream()) });
        var options = _api.Options();
        options.RetryPolicy = options.RetryPolicy! with { MaxAttempts = 1 };
        using var t = new Transport(options);
        var call = t.RequestAsync(RequestOptions.Get("/v2/accounts"));
        Assert.Same(call, await Task.WhenAny(call, Task.Delay(TimeSpan.FromSeconds(3))));
        await Assert.ThrowsAsync<TesoteTimeoutException>(() => call);
    }

    [Fact]
    public async Task EveryMutationHasAContentType()
    {
        using var t = new Transport(_api.Options());
        foreach (var method in new[] { "POST", "PUT", "PATCH", "DELETE" })
        {
            _api.Answer("{}");
            await t.RequestAsync(new RequestOptions { Method = method, Path = "/x" });
            Assert.Equal("application/json", _api.Sent[^1].ContentType);
        }
    }

    [Fact]
    public async Task ASuccessBodyThatIsNotJsonThrowsAndIsNotCached()
    {
        _api.Answer("{\"accounts\":[").Answer("{\"accounts\":[]}");
        var options = _api.Options();
        options.CacheBackend = new InMemoryCacheBackend();
        using var t = new Transport(options);
        var get = RequestOptions.Get("/v2/accounts");
        get.CacheTtl = TimeSpan.FromMinutes(1);
        var ex = await Assert.ThrowsAsync<TransportException>(() => t.RequestAsync(get));
        Assert.Equal("INVALID_RESPONSE", ex.ErrorCode);
        Assert.Equal(200, ex.HttpStatus);
        Assert.NotNull((await t.RequestAsync(get))!["accounts"]);
    }

    [Fact]
    public async Task TheCacheIsSeparatePerApiKeyAndBaseUrl()
    {
        var shared = new InMemoryCacheBackend();
        _api.Answer("{\"owner\":\"first\"}").Answer("{\"owner\":\"second\"}").Answer("{\"owner\":\"third\"}");

        async Task<string> Owner(string apiKey, string baseUrl)
        {
            var options = _api.Options(apiKey);
            options.BaseUrl = baseUrl;
            options.CacheBackend = shared;
            using var t = new Transport(options);
            var get = RequestOptions.Get("/v2/accounts");
            get.CacheTtl = TimeSpan.FromMinutes(1);
            return (await t.RequestAsync(get))!["owner"]!.GetValue<string>();
        }

        Assert.Equal("first", await Owner("sk_first", "https://api.example.test"));
        Assert.Equal("second", await Owner("sk_second", "https://api.example.test"));
        Assert.Equal("third", await Owner("sk_first", "https://other.example.test"));
        Assert.Equal("first", await Owner("sk_first", "https://api.example.test"));
    }

    private sealed class StalledStream : MemoryStream
    {
        public override async ValueTask<int> ReadAsync(Memory<byte> buffer, CancellationToken cancellationToken = default)
        {
            await Task.Delay(Timeout.Infinite, cancellationToken);
            return 0;
        }

        public override async Task CopyToAsync(Stream destination, int bufferSize, CancellationToken cancellationToken)
        {
            await Task.Delay(Timeout.Infinite, cancellationToken);
        }
    }
}
