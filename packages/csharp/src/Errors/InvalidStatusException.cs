using System;

namespace Tesote.Sdk.Errors;

/// <summary>400 INVALID_STATUS — the message lists the values the API takes.</summary>
public sealed class InvalidStatusException : ApiException
{
    /// <summary>Construct with the full required-field set.</summary>
    public InvalidStatusException(
        string? message, string? errorCode, int httpStatus,
        string? requestId, string? errorId, int? retryAfter,
        string? responseBody, RequestSummary? requestSummary,
        int attempts, Exception? cause)
        : base(message, errorCode, httpStatus, requestId, errorId,
               retryAfter, responseBody, requestSummary, attempts, cause)
    {
    }
}
