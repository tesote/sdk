package com.tesote.sdk.errors;

/**
 * Lower-level failure with no usable HTTP response (DNS, TLS, timeout, reset),
 * or, with {@link #INVALID_RESPONSE}, a success answer that cannot be read.
 */
public class TransportException extends TesoteException {
    /** Error code of a 2xx answer that is not what the operation returns. */
    public static final String INVALID_RESPONSE = "INVALID_RESPONSE";

    public TransportException(String message, String errorCode, int httpStatus,
                              String requestId, String errorId, Integer retryAfter,
                              String responseBody, RequestSummary requestSummary,
                              int attempts, Throwable cause) {
        super(message, errorCode, httpStatus, requestId, errorId,
                retryAfter, responseBody, requestSummary, attempts, cause);
    }
}
