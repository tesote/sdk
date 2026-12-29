using System;

namespace Tesote.Sdk.Errors;

/// <summary>403 FORBIDDEN_ACTION_SCOPE — the API key may not do this.</summary>
public sealed class ForbiddenActionScopeException : ApiException
{
    /// <summary>Construct with the full required-field set.</summary>
    public ForbiddenActionScopeException(
        string? message, string? errorCode, int httpStatus,
        string? requestId, string? errorId, int? retryAfter,
        string? responseBody, RequestSummary? requestSummary,
        int attempts, Exception? cause)
        : base(message, errorCode, httpStatus, requestId, errorId,
               retryAfter, responseBody, requestSummary, attempts, cause)
    {
    }
}
