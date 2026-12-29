using System;
using System.Globalization;
using System.Linq;
using System.Net.Http;
using System.Text.Json;
using System.Text.Json.Nodes;

namespace Tesote.Sdk.Internal;

/// <summary>Reads what the API says around the body of an answer.</summary>
internal static class AnswerHeaders
{
    public static string? First(HttpResponseMessage response, string name)
    {
        if (response.Headers.TryGetValues(name, out var values) || response.Content.Headers.TryGetValues(name, out values))
        {
            return values.FirstOrDefault();
        }
        return null;
    }

    public static RateLimitSnapshot RateLimit(HttpResponseMessage response) => new(
        ParseInt(First(response, "X-RateLimit-Limit")),
        ParseInt(First(response, "X-RateLimit-Remaining")),
        ParseResetAt(First(response, "X-RateLimit-Reset")));

    /// <summary>Seconds to wait, from the header or else the error envelope; null when neither says.</summary>
    public static int? RetryAfter(HttpResponseMessage response, JsonObject? envelope)
    {
        var inBody = envelope?["retry_after"];
        return ParseSeconds(First(response, "Retry-After"))
            ?? (inBody?.GetValueKind() == JsonValueKind.Number ? ParseSeconds(inBody.ToJsonString()) : null);
    }

    /// <summary>Rounded up; the largest int for a number that is larger.</summary>
    private static int? ParseSeconds(string? raw)
        => double.TryParse(raw, NumberStyles.Float, CultureInfo.InvariantCulture, out var seconds) && seconds >= 0
            ? (int)Math.Min(Math.Ceiling(seconds), int.MaxValue)
            : null;

    private static int ParseInt(string? raw)
        => int.TryParse(raw, NumberStyles.Integer, CultureInfo.InvariantCulture, out var v) ? v : -1;

    private static DateTimeOffset? ParseResetAt(string? raw)
    {
        if (long.TryParse(raw, NumberStyles.Integer, CultureInfo.InvariantCulture, out var epoch))
        {
            return DateTimeOffset.FromUnixTimeSeconds(epoch);
        }
        return DateTimeOffset.TryParse(raw, CultureInfo.InvariantCulture, DateTimeStyles.AssumeUniversal, out var iso) ? iso : null;
    }
}
