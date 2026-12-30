using System.Net;
using System.Net.Sockets;
using System.Text;
using System.Text.Json.Nodes;
using Tesote.Sdk.Errors;
using Tesote.Sdk.Internal;
using Tesote.Sdk.V1;
using Tesote.Sdk.V2;
using Xunit;
using TransactionsClient = Tesote.Sdk.V2.TransactionsClient;

namespace Tesote.Sdk.Tests;

/// <summary>What a whole answer is, and that nothing less is returned or cached.</summary>
public sealed class AnswersTests
{
    private const string Accounts = "{\"accounts\":[],\"pagination\":{\"total_pages\":0}}";
    private const string List = "{\"transactions\":[],\"pagination\":{\"has_more\":false,\"total_count\":0}}";
    private const string Account = "{\"account\":{\"id\":\"a1\"}}";
    private const string One = "{\"transaction\":{\"id\":\"t1\"}}";
    private const string Sync = "{\"added\":[],\"modified\":[],\"removed\":[],\"next_cursor\":null,\"has_more\":false}";

    private readonly ScriptedHandler _api = new();

    private static async Task AssertUnreadable(string key, Func<Task> call)
    {
        var ex = await Assert.ThrowsAsync<TransportException>(call);
        Assert.Equal("INVALID_RESPONSE", ex.ErrorCode);
        Assert.Contains(key, ex.Message);
    }

    [Fact]
    public async Task HalfAnAnswerThrows()
    {
        using var v1 = new V1Client(_api.Options());
        using var v2 = new V2Client(_api.Options());
        var t = v2.Transactions;
        foreach (var (whole, call) in new (string, Func<Task>)[]
        {
            (Accounts, () => v1.Accounts.ListAsync()),
            (List, () => v1.Transactions.ListForAccountAsync("a1")),
            (Account, () => v1.Accounts.GetAsync("a1")),
            (One, () => v1.Transactions.GetAsync("t1")),
            (Account, () => v2.Accounts.GetAsync("a1")),
            (One, () => t.GetAsync("t1")),
            ("{\"client\":{\"id\":\"c1\"}}", () => v2.Status.WhoamiAsync()),
            ("{\"sessions\":[]}", () => v2.SyncSessions.ListAsync("a1")),
            ("{\"results\":[]}", () => t.BulkAsync(["a1"])),
            (Accounts, () => v2.Accounts.ListAsync()),
            (List, () => t.ListForAccountAsync("a1")),
            (List, () => t.SearchAsync("x")),
            (Sync, () => t.SyncAsync("a1", new TransactionsClient.SyncRequest { Cursor = "c0" })),
            (Sync, () => t.SyncLegacyAsync(new TransactionsClient.SyncRequest { AccountId = "a1" })),
        })
        {
            _api.Answer(whole);
            await call();
            foreach (var (key, value) in JsonNode.Parse(whole)!.AsObject())
            {
                if (key == "next_cursor")
                {
                    continue;
                }
                _api.Answer(whole.Replace($"\"{key}\"", "\"other\"", StringComparison.Ordinal));
                await AssertUnreadable(key, call);
                foreach (var wrong in Wrong(key, value!))
                {
                    var half = JsonNode.Parse(whole)!.AsObject();
                    half[key] = JsonNode.Parse(wrong);
                    _api.Answer(half.ToJsonString());
                    await AssertUnreadable(key, call);
                }
            }
        }
    }

    /// <summary>What a key must not be: neither null, nor an object for a list, nor a list for an object.</summary>
    private static string[] Wrong(string key, JsonNode value) => value switch
    {
        JsonArray => ["null", "{}", "false", "[null]", "[[]]"],
        JsonObject when key == "pagination" => ["null", "[]", "false", "{}"],
        JsonObject => ["null", "[]", "false", "[{}]"],
        _ => ["null"],
    };

    [Theory]
    [InlineData("0")]
    [InlineData("-1")]
    [InlineData("\"50\"")]
    [InlineData("true")]
    public async Task ABulkReadNeedsAPageSizeToTellAFullPage(string size)
    {
        _api.Answer("{\"results\":[{\"account_id\":\"a1\",\"transactions\":[],\"pagination\":{\"per_page\":" + size + "}}]}");
        using var client = new V2Client(_api.Options());
        await AssertUnreadable("per_page", () => client.Transactions.BulkAsync(["a1"]));
    }

    [Theory]
    [InlineData("text/html")]
    [InlineData("text/plain")]
    [InlineData("application/json")]
    public async Task TheBodyAndNotTheMediaTypeMakesAnAnswer(string type)
    {
        foreach (var body in new[] { "<html>Sign in</html>", Accounts })
        {
            _api.Then(() => new HttpResponseMessage { Content = new StringContent(body, Encoding.UTF8, type) });
        }
        var options = _api.Options();
        options.CacheBackend = new InMemoryCacheBackend();
        using var client = new V2Client(options);
        await AssertUnreadable("not JSON", () => client.Accounts.ListAsync());
        Assert.Empty((await client.Accounts.ListAsync()).Accounts);
        Assert.Empty((await client.Accounts.ListAsync()).Accounts);
        Assert.Equal(2, _api.Sent.Count);
    }

    [Theory]
    [InlineData("account_id")]
    [InlineData("transactions")]
    [InlineData("pagination")]
    [InlineData("per_page")]
    public async Task ABulkReadNeedsEveryKeyOfEveryAccount(string key)
    {
        const string entry = "{\"account_id\":\"a0\",\"transactions\":[],\"pagination\":{\"per_page\":50}}";
        _api.Answer("{\"results\":[" + entry + "," + entry.Replace(key, "other", StringComparison.Ordinal) + "]}");
        using var client = new V2Client(_api.Options());
        await AssertUnreadable(key, () => client.Transactions.BulkAsync(["a0", "a1"]));
    }

    [Fact]
    public async Task OnlyAWholeAnswerIsCached()
    {
        _api.Answer("{}").Answer(Accounts.Replace("[]", "[{\"id\":\"a1\"}]", StringComparison.Ordinal));
        var options = _api.Options();
        options.CacheBackend = new InMemoryCacheBackend();
        using var client = new V2Client(options);
        await AssertUnreadable("accounts", () => client.Accounts.ListAsync());
        Assert.Single((await client.Accounts.ListAsync()).Accounts);
        Assert.Single((await client.Accounts.ListAsync()).Accounts);
        Assert.Equal(2, _api.Sent.Count);
    }

    [Fact]
    public async Task AnEntryThatIsNoWholeAnswerIsNotUsed()
    {
        _api.Answer("{}").Answer(Accounts);
        var options = _api.Options();
        options.CacheBackend = new InMemoryCacheBackend();
        using var t = new Transport(options);
        await t.RequestAsync(CachedGet("/v2/accounts"));
        using var client = new V2Client(options);
        Assert.Empty((await client.Accounts.ListAsync()).Accounts);
        Assert.Equal(2, _api.Sent.Count);
    }

    private Transport CachedTransport(HttpMessageHandler? handler = null)
    {
        var options = _api.Options();
        options.CacheBackend = new InMemoryCacheBackend();
        options.HttpHandler = handler ?? _api;
        return new Transport(options);
    }

    private static RequestOptions CachedGet(string path) => new() { Path = path, CacheTtl = TimeSpan.FromMinutes(1) };

    [Fact]
    public async Task AMutationInvalidatesTheCacheAlsoWhenItsAnswerCannotBeRead()
    {
        _api.Answer("{\"n\":1}").Answer("{\"message\":").Answer("{\"n\":2}");
        using var t = CachedTransport();
        await t.RequestAsync(CachedGet("/v2/accounts/a1"));
        await AssertUnreadable("JSON", () => t.RequestAsync(new RequestOptions { Method = "PATCH", Path = "/v2/accounts/a1" }));
        Assert.Equal(2, (await t.RequestAsync(CachedGet("/v2/accounts/a1")))!["n"]!.GetValue<int>());
    }

    [Fact]
    public async Task TheCacheIsSeparatePerCredentialSent()
    {
        using var t = CachedTransport(new EchoHandler());
        foreach (var (name, key) in new[]
        {
            ("", "sk_test"), ("Authorization", "sk_first"), ("authorization", "sk_second"), ("AUTHORIZATION", "sk_first"), ("", "sk_test"),
        })
        {
            var get = CachedGet("/v2/accounts");
            get.ExtraHeaders = name.Length == 0 ? null : new Dictionary<string, string> { [name] = "Bearer " + key };
            Assert.Equal("Bearer " + key, (await t.RequestAsync(get))!["sent"]!.GetValue<string>());
        }
    }

    /// <summary>Answers with every Authorization value it got.</summary>
    private sealed class EchoHandler : HttpMessageHandler
    {
        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken)
            => Task.FromResult(new HttpResponseMessage
            {
                Content = new StringContent($"{{\"sent\":\"{string.Join(" and ", request.Headers.GetValues("Authorization"))}\"}}"),
            });
    }

    [Theory]
    [InlineData("61", "")]
    [InlineData("99999999999999999999", "")]
    [InlineData("", ",\"retry_after\":3600")]
    [InlineData("", ",\"retry_after\":99999999999999999999")]
    [InlineData("", ",\"retry_after\":1e999")]
    public async Task ALongRetryAfterIsNotWaitedFor(string header, string inBody)
    {
        _api.Then(() => Limited(header, inBody)).Answer("{}");
        using var t = new Transport(_api.Options());
        var call = t.RequestAsync(RequestOptions.Get("/v2/accounts"));
        Assert.Same(call, await Task.WhenAny(call, Task.Delay(TimeSpan.FromSeconds(3))));
        var ex = await Assert.ThrowsAsync<RateLimitExceededException>(() => call);
        Assert.True(ex.RetryAfter > 60);
        Assert.Single(_api.Sent);
    }

    [Theory]
    [InlineData("1", "", 1000)]
    [InlineData("0.4", "", 400)]
    [InlineData("", ",\"retry_after\":0.4", 400)]
    public async Task AShortRetryAfterIsWaitedForInFull(string header, string inBody, int milliseconds)
    {
        _api.Then(() => Limited(header, inBody)).Answer("{}");
        var waits = new List<TimeSpan>();
        var over = new TaskCompletionSource();
        using var t = new Transport(_api.Options())
        {
            Wait = (time, _) =>
            {
                waits.Add(time);
                return over.Task;
            },
        };
        var call = t.RequestAsync(RequestOptions.Get("/v2/accounts"));
        Assert.Equal(TimeSpan.FromMilliseconds(milliseconds), Assert.Single(waits));
        Assert.Single(_api.Sent);
        over.SetResult();
        await call;
        Assert.Equal(2, _api.Sent.Count);
    }

    [Fact]
    public async Task RetryAfterOfAnExceptionIsWholeSeconds()
    {
        _api.Then(() => Limited("0.4", string.Empty));
        var options = _api.Options();
        options.RetryPolicy = options.RetryPolicy! with { MaxAttempts = 1 };
        using var t = new Transport(options);
        var ex = await Assert.ThrowsAsync<RateLimitExceededException>(() => t.RequestAsync(RequestOptions.Get("/v2/accounts")));
        Assert.Equal(1, ex.RetryAfter);
    }

    private static HttpResponseMessage Limited(string header, string inBody)
    {
        var answer = new HttpResponseMessage(HttpStatusCode.TooManyRequests)
        {
            Content = new StringContent("{\"error_code\":\"RATE_LIMIT_EXCEEDED\"" + inBody + "}"),
        };
        if (header.Length > 0)
        {
            answer.Headers.TryAddWithoutValidation("Retry-After", header);
        }
        return answer;
    }

    [Fact]
    public async Task SearchNeedsAFilter()
    {
        using var client = new V2Client(_api.Options());
        var t = client.Transactions;
        foreach (var call in new Func<Task>[]
        {
            () => t.SearchAsync(null),
            () => t.SearchAsync("", limit: 10, offset: 10),
            () => t.SearchAsync(null, filters: new TransactionsClient.ListFilters { Page = 2, PerPage = 10 }),
            () => t.SearchAsync(null, filters: new TransactionsClient.ListFilters { StartDate = "2026-01-01", EndDate = "2026-01-31" }),
        })
        {
            _api.Answer(List);
            await Assert.ThrowsAsync<ArgumentException>(call);
        }
        Assert.Empty(_api.Sent);
        await t.SearchAsync(null, accountId: "a1");
        await t.SearchAsync(null, filters: new TransactionsClient.ListFilters { Status = "posted" });
    }

    // The client's own handler keeps connections open, and could send again over a new one by itself.
    [Theory]
    [InlineData(true)]
    [InlineData(false)]
    public async Task AMutationGoesOverADroppedConnectionOnce(bool withBody)
    {
        using var listener = new TcpListener(IPAddress.Loopback, 0);
        listener.Start();
        var posts = 0;
        using var stop = new CancellationTokenSource();
        var server = Task.Run(async () =>
        {
            while (!stop.IsCancellationRequested)
            {
                using var connection = await listener.AcceptTcpClientAsync(stop.Token);
                var stream = connection.GetStream();
                var buffer = new byte[4096];
                while (true)
                {
                    var read = await stream.ReadAsync(buffer, stop.Token);
                    if (read == 0)
                    {
                        break;
                    }
                    if (Encoding.ASCII.GetString(buffer, 0, read).StartsWith("POST", StringComparison.Ordinal))
                    {
                        Interlocked.Increment(ref posts);
                        break;
                    }
                    await stream.WriteAsync("HTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\n{}"u8.ToArray(), stop.Token);
                }
            }
        });
        var options = _api.Options();
        options.HttpHandler = null;
        options.BaseUrl = "http://127.0.0.1:" + ((IPEndPoint)listener.LocalEndpoint).Port;
        using var t = new Transport(options);
        await t.RequestAsync(RequestOptions.Get("/status"));
        var post = new RequestOptions { Method = "POST", Path = "/v2/transactions/sync", Body = withBody ? "{}"u8.ToArray() : null };
        await Assert.ThrowsAnyAsync<TransportException>(() => t.RequestAsync(post));
        await stop.CancelAsync();
        await Record.ExceptionAsync(() => server);
        Assert.Equal(1, posts);
    }
}
