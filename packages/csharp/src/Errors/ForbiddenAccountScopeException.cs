using System;

namespace Tesote.Sdk.Errors;

/// <summary>403 FORBIDDEN_ACCOUNT_SCOPE — the API key may not read this account.</summary>
public sealed class ForbiddenAccountScopeException : ApiException
{
    /// <summary>Construct with the full required-field set.</summary>
    public ForbiddenAccountScopeException(
        string? message, string? errorCode, int httpStatus,
        string? requestId, string? errorId, int? retryAfter,
        string? responseBody, RequestSummary? requestSummary,
        int attempts, Exception? cause)
        : base(message, errorCode, httpStatus, requestId, errorId,
               retryAfter, responseBody, requestSummary, attempts, cause)
    {
    }
}
