using System;

namespace Tesote.Sdk.Errors;

/// <summary>503 QUERY_TIMEOUT — too slow on the server. Narrow the query; it is not retried.</summary>
public sealed class QueryTimeoutException : ServiceUnavailableException
{
    /// <summary>Construct with the full required-field set.</summary>
    public QueryTimeoutException(
        string? message, string? errorCode, int httpStatus,
        string? requestId, string? errorId, int? retryAfter,
        string? responseBody, RequestSummary? requestSummary,
        int attempts, Exception? cause)
        : base(message, errorCode, httpStatus, requestId, errorId,
               retryAfter, responseBody, requestSummary, attempts, cause)
    {
    }
}
