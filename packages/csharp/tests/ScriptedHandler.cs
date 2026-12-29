using System.Net;
using System.Text;

namespace Tesote.Sdk.Tests;

/// <summary>Answers each request with the next step and records what was sent.</summary>
internal sealed class ScriptedHandler : HttpMessageHandler
{
    private readonly Queue<Func<HttpResponseMessage>> _steps = new();

    public List<(string Method, Uri Url, string? Body, string? ContentType)> Sent { get; } = [];

    public ScriptedHandler Answer(string body, int status = 200)
    {
        return Then(() => new HttpResponseMessage((HttpStatusCode)status)
        {
            Content = new StringContent(body, Encoding.UTF8, "application/json"),
        });
    }

    public ScriptedHandler Then(Func<HttpResponseMessage> step)
    {
        _steps.Enqueue(step);
        return this;
    }

    public ClientOptions Options(string apiKey = "sk_test") => new()
    {
        ApiKey = apiKey,
        BaseUrl = "https://api.example.test",
        RequestTimeout = TimeSpan.FromMilliseconds(300),
        RetryPolicy = new RetryPolicy(3, TimeSpan.FromMilliseconds(1), TimeSpan.FromMilliseconds(2), true),
        HttpHandler = this,
    };

    protected override async Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken)
    {
        var body = request.Content is null ? null : await request.Content.ReadAsStringAsync(cancellationToken);
        Sent.Add((request.Method.Method, request.RequestUri!, body, request.Content?.Headers.ContentType?.MediaType));
        return _steps.Dequeue()();
    }
}
