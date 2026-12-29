package com.tesote.sdk.internal;

import com.fasterxml.jackson.databind.JsonNode;

import java.util.List;
import java.util.Map;

import static java.util.Map.entry;

/**
 * The keys each JSON answer must have. Without one of them it is not the answer the SDK
 * reads and would look empty. How a key says what its value is, is written at
 * Transport.Options.requiredKeys. bin/check_parity.py compares them with the API
 * description in spec/.
 */
public final class Answers {
    static final Map<String, List<String>> KEYS = Map.ofEntries(
            entry("GET /status", List.of("status")),
            entry("GET /whoami", List.of("client{}")),
            entry("GET /v1/accounts", List.of("accounts[]", "pagination.total_pages")),
            entry("GET /v1/accounts/{account_id}", List.of("account{}")),
            entry("GET /v1/accounts/{account_id}/transactions",
                    List.of("transactions[]", "pagination.has_more")),
            entry("GET /v1/transactions/{transaction_id}", List.of("transaction{}")),
            entry("GET /v2/status", List.of("status")),
            entry("GET /v2/whoami", List.of("client{}")),
            entry("GET /v2/accounts", List.of("accounts[]", "pagination.total_pages")),
            entry("GET /v2/accounts/{account_id}", List.of("account{}")),
            entry("POST /v2/accounts/{account_id}/sync", List.of("sync_session_id")),
            entry("GET /v2/accounts/{account_id}/transactions",
                    List.of("transactions[]", "pagination.has_more")),
            entry("POST /v2/accounts/{account_id}/transactions/sync",
                    List.of("added[]", "modified[]", "removed[]", "has_more")),
            entry("GET /v2/accounts/{account_id}/sync_sessions", List.of("sessions[]")),
            entry("GET /v2/accounts/{account_id}/sync_sessions/{session_id}", List.of("id")),
            entry("POST /v2/transactions/sync", List.of("added[]", "modified[]", "removed[]", "has_more")),
            entry("POST /v2/transactions/bulk",
                    List.of("results[].account_id", "results[].transactions[]", "results[].pagination.per_page#")),
            entry("GET /v2/transactions/search", List.of("transactions[]", "pagination.total_count")),
            entry("GET /v2/transactions/{transaction_id}", List.of("transaction{}")));

    private Answers() {}

    /**
     * The first of {@code keys} that the answer does not have, or has as something else; null
     * when it has them all.
     */
    public static String missingKey(JsonNode answer, List<String> keys) {
        for (String key : keys) {
            if (!has(answer, List.of(key.split("\\.")))) return key;
        }
        return null;
    }

    private static boolean has(JsonNode answer, List<String> path) {
        if (!answer.isObject()) return false;
        String key = path.get(0);
        List<String> rest = path.subList(1, path.size());
        JsonNode value = answer.path(key.replaceAll("\\W", ""));
        if (key.endsWith("[]")) {
            if (!value.isArray()) return false;
            for (JsonNode entry : value) {
                if (!(rest.isEmpty() ? entry.isObject() : has(entry, rest))) return false;
            }
            return true;
        }
        if (key.endsWith("{}")) return value.isObject();
        if (key.endsWith("#")) return value.isNumber() && value.doubleValue() >= 1;
        return rest.isEmpty() ? !value.isMissingNode() && !value.isNull() : has(value, rest);
    }
}
