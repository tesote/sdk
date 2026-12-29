package com.tesote.sdk.errors;

/** 400 {@code INVALID_STATUS}: the message lists the values the API takes. */
public final class InvalidStatusException extends ApiException {
    public InvalidStatusException(String message, String errorCode, int httpStatus,
                                  String requestId, String errorId, Integer retryAfter,
                                  String responseBody, RequestSummary requestSummary,
                                  int attempts, Throwable cause) {
        super(message, errorCode, httpStatus, requestId, errorId,
                retryAfter, responseBody, requestSummary, attempts, cause);
    }
}
