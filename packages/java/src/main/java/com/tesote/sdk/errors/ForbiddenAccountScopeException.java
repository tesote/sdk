package com.tesote.sdk.errors;

/** 403 {@code FORBIDDEN_ACCOUNT_SCOPE}: the API key may not read this account. */
public final class ForbiddenAccountScopeException extends ApiException {
    public ForbiddenAccountScopeException(String message, String errorCode, int httpStatus,
                                          String requestId, String errorId, Integer retryAfter,
                                          String responseBody, RequestSummary requestSummary,
                                          int attempts, Throwable cause) {
        super(message, errorCode, httpStatus, requestId, errorId,
                retryAfter, responseBody, requestSummary, attempts, cause);
    }
}
