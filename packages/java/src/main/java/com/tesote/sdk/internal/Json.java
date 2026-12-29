package com.tesote.sdk.internal;

import com.fasterxml.jackson.core.JsonProcessingException;
import com.fasterxml.jackson.databind.DeserializationFeature;
import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;

import java.io.IOException;

/**
 * Thin wrapper around a single shared {@link ObjectMapper}. ObjectMapper is
 * thread-safe once configured; sharing avoids re-allocating per request.
 *
 * <p>No JSR-310 module: the SDK keeps jackson-databind as its only runtime
 * dep, so date/time API fields are exposed as {@code String} on the model
 * records and callers parse with {@link java.time.OffsetDateTime#parse}.
 */
public final class Json {
    public static final ObjectMapper MAPPER = new ObjectMapper()
            // why: without it the first value is taken for the whole body, whatever follows.
            .enable(DeserializationFeature.FAIL_ON_TRAILING_TOKENS);

    private Json() {}

    /** Parses an answer. An empty body is a missing node; a body that is not JSON throws. */
    public static JsonNode parse(byte[] bytes) throws IOException {
        if (bytes == null || bytes.length == 0) return MAPPER.missingNode();
        return MAPPER.readTree(bytes);
    }

    /** Parses an error envelope. A proxy may answer with HTML: that is a missing node. */
    public static JsonNode parseOrMissing(byte[] bytes) {
        try {
            return parse(bytes);
        } catch (IOException e) {
            return MAPPER.missingNode();
        }
    }

    public static byte[] toBytes(Object value) {
        try {
            return MAPPER.writeValueAsBytes(value);
        } catch (JsonProcessingException e) {
            throw new IllegalStateException("failed to serialize " + value.getClass(), e);
        }
    }
}
