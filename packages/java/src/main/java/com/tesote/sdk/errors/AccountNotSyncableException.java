package com.tesote.sdk.errors;

/** 422 {@code ACCOUNT_NOT_SYNCABLE}: no bank connection of the account can be synced. */
public final class AccountNotSyncableException extends UnprocessableContentException {
    public AccountNotSyncableException(String message, String errorCode, int httpStatus,
                                       String requestId, String errorId, Integer retryAfter,
                                       String responseBody, RequestSummary requestSummary,
                                       int attempts, Throwable cause) {
        super(message, errorCode, httpStatus, requestId, errorId,
                retryAfter, responseBody, requestSummary, attempts, cause);
    }
}
