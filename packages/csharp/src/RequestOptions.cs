using System;
using System.Collections.Generic;

namespace Tesote.Sdk;

/// <summary>Per-request options. Resource clients construct one for each call.</summary>
public sealed class RequestOptions
{
    /// <summary>HTTP method (default <c>GET</c>).</summary>
    public string Method { get; set; } = "GET";

    /// <summary>Request path appended to the base URL, e.g. <c>/v2/accounts</c>.</summary>
    public string Path { get; set; } = "/";

    /// <summary>Optional query parameters; null means none.</summary>
    public IReadOnlyDictionary<string, string>? Query { get; set; }

    /// <summary>Optional UTF-8 request body, sent as <c>application/json</c>.</summary>
    public byte[]? Body { get; set; }

    /// <summary>Optional shape descriptor for error summaries (no PII).</summary>
    public string? BodyShape { get; set; }

    /// <summary>Caller-supplied idempotency key; auto-generated for mutations when null.</summary>
    public string? IdempotencyKey { get; set; }

    /// <summary>
    /// Whether the request may be sent again when its answer is lost. Null: yes for a GET or a HEAD, no for
    /// the rest. The API does not read Idempotency-Key, so a key does not make a request safe.
    /// </summary>
    public bool? RetrySafe { get; set; }

    /// <summary>Opt-in TTL for the response cache. Null disables caching.</summary>
    public TimeSpan? CacheTtl { get; set; }

    /// <summary>Optional extra headers; one replaces the header of the same name that the SDK sets.</summary>
    public IReadOnlyDictionary<string, string>? ExtraHeaders { get; set; }

    /// <summary>
    /// Keys the answer must have, and not as null; an answer without one throws a
    /// <see cref="Errors.TransportException"/> and is not cached. <c>results[]</c> is a list of objects,
    /// <c>account{}</c> an object, <c>per_page#</c> a number of 1 or more, and
    /// <c>results[].account_id</c> the key account_id of every entry of results.
    /// </summary>
    public IReadOnlyList<string> RequiredKeys { get; set; } = [];

    /// <summary>Convenience factory for a GET request to the given path.</summary>
    public static RequestOptions Get(string path)
    {
        ArgumentNullException.ThrowIfNull(path);
        return new RequestOptions { Method = "GET", Path = path };
    }
}
