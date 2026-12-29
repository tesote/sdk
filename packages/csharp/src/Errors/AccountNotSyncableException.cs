using System;

namespace Tesote.Sdk.Errors;

/// <summary>422 ACCOUNT_NOT_SYNCABLE — no bank connection of the account can be synced.</summary>
public sealed class AccountNotSyncableException : UnprocessableContentException
{
    /// <summary>Construct with the full required-field set.</summary>
    public AccountNotSyncableException(
        string? message, string? errorCode, int httpStatus,
        string? requestId, string? errorId, int? retryAfter,
        string? responseBody, RequestSummary? requestSummary,
        int attempts, Exception? cause)
        : base(message, errorCode, httpStatus, requestId, errorId,
               retryAfter, responseBody, requestSummary, attempts, cause)
    {
    }
}
