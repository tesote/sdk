package com.tesote.sdk.internal;

import com.tesote.sdk.errors.ConfigException;

import java.util.LinkedHashMap;
import java.util.Map;

/**
 * Request parameters by their name in the API. Skips null values so callers
 * don't have to gate every {@code .put} on a not-null check, and refuses one name with
 * two values.
 */
public final class Params {
    /** Rows per page when neither limit nor per_page is given. */
    private static final int DEFAULT_PER_PAGE = 50;

    private final Map<String, Object> values = new LinkedHashMap<>();

    public static Params of() { return new Params(); }

    public Params put(String key, Object value) {
        if (value == null) return this;
        Object given = values.putIfAbsent(key, value);
        if (given != null && !given.equals(value)) {
            throw new ConfigException(key + " is given twice, with different values");
        }
        return this;
    }

    /**
     * Puts limit and offset as the page and per_page the API reads. Throws when
     * they do not name exactly one page.
     */
    public Params putPage(Integer limit, Integer offset, int maxPerPage) {
        if (limit == null && offset == null) return this;
        if (values.containsKey("page") || values.containsKey("per_page")) {
            throw new ConfigException("give page and perPage, or limit and offset, not both");
        }
        int size = limit == null ? DEFAULT_PER_PAGE : limit;
        int skip = offset == null ? 0 : offset;
        if (size < 1 || size > maxPerPage) {
            throw new ConfigException("limit must be from 1 to " + maxPerPage);
        }
        if (skip < 0 || skip % size != 0) {
            throw new ConfigException("offset must be a multiple of limit (" + size + "): the API pages by page");
        }
        return put("per_page", size).put("page", skip / size + 1);
    }

    public Map<String, Object> asMap() { return values; }
}
