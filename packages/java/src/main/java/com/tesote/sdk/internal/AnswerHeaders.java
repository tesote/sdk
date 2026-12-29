package com.tesote.sdk.internal;

import com.fasterxml.jackson.databind.JsonNode;
import com.tesote.sdk.RateLimitSnapshot;

import java.net.http.HttpResponse;
import java.time.Instant;
import java.time.format.DateTimeParseException;

/** Reads what the API says around the body of an answer. */
public final class AnswerHeaders {
    private AnswerHeaders() {}

    public static String first(HttpResponse<?> response, String name) {
        return response.headers().firstValue(name).orElse(null);
    }

    public static RateLimitSnapshot rateLimit(HttpResponse<?> response) {
        return new RateLimitSnapshot(
                parseInt(first(response, "X-RateLimit-Limit")),
                parseInt(first(response, "X-RateLimit-Remaining")),
                parseResetAt(first(response, "X-RateLimit-Reset")));
    }

    /** Seconds to wait, from the header or else the error envelope; null when neither says. */
    public static Integer retryAfter(HttpResponse<?> response, JsonNode envelope) {
        Integer fromHeader = parseSeconds(first(response, "Retry-After"));
        return fromHeader != null ? fromHeader : parseSeconds(envelope.path("retry_after").asText(null));
    }

    /** Rounded up; the largest int for a number that is larger. */
    private static Integer parseSeconds(String raw) {
        if (raw == null || raw.isBlank()) return null;
        try {
            double seconds = Double.parseDouble(raw.trim());
            return seconds >= 0 ? (int) Math.min(Math.ceil(seconds), Integer.MAX_VALUE) : null;
        } catch (NumberFormatException e) {
            return null;
        }
    }

    private static int parseInt(String raw) {
        if (raw == null) return -1;
        try {
            return Integer.parseInt(raw.trim());
        } catch (NumberFormatException e) {
            return -1;
        }
    }

    private static Instant parseResetAt(String raw) {
        if (raw == null || raw.isBlank()) return null;
        try {
            return Instant.ofEpochSecond(Long.parseLong(raw.trim()));
        } catch (NumberFormatException ignored) {
            // why: server sometimes sends ISO-8601; fall through.
        }
        try {
            return Instant.parse(raw.trim());
        } catch (DateTimeParseException ignored) {
            return null;
        }
    }
}
