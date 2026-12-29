package com.tesote.sdk.errors;

/** 503 {@code QUERY_TIMEOUT}: too slow on the server. Narrow the query; it is not retried. */
public final class QueryTimeoutException extends ServiceUnavailableException {
    public QueryTimeoutException(String message, String errorCode, int httpStatus,
                                 String requestId, String errorId, Integer retryAfter,
                                 String responseBody, RequestSummary requestSummary,
                                 int attempts, Throwable cause) {
        super(message, errorCode, httpStatus, requestId, errorId,
                retryAfter, responseBody, requestSummary, attempts, cause);
    }
}
