package com.tesote.sdk.internal;

import com.fasterxml.jackson.core.JsonProcessingException;
import com.fasterxml.jackson.databind.JsonNode;
import com.tesote.sdk.Transport;
import com.tesote.sdk.errors.ConfigException;
import com.tesote.sdk.errors.TransportException;

import java.net.URLEncoder;
import java.nio.charset.StandardCharsets;
import java.time.Duration;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;

import static java.util.Map.entry;

/**
 * One call of the API. {@link #PARAMETERS} has every operation the SDK calls and
 * every parameter name it may send with it: bin/check_parity.py compares it with
 * the API description in spec/, and nothing else is sent.
 */
public final class Operation {
    private static final Map<String, List<String>> PARAMETERS = Map.ofEntries(
            entry("GET /status", List.of()),
            entry("GET /whoami", List.of()),
            entry("GET /v1/accounts", List.of("page", "per_page", "sort", "include")),
            entry("GET /v1/accounts/{account_id}", List.of()),
            entry("GET /v1/accounts/{account_id}/transactions", List.of(
                    "start_date", "end_date", "scope", "page", "per_page",
                    "transactions_after_id", "transactions_before_id")),
            entry("GET /v1/transactions/{transaction_id}", List.of()),
            entry("GET /v2/status", List.of()),
            entry("GET /v2/whoami", List.of()),
            entry("GET /v2/accounts", List.of("page", "per_page", "sort", "include")),
            entry("GET /v2/accounts/{account_id}", List.of()),
            entry("POST /v2/accounts/{account_id}/sync", List.of()),
            entry("GET /v2/accounts/{account_id}/transactions", List.of(
                    "start_date", "end_date", "scope", "page", "per_page",
                    "transactions_after_id", "transactions_before_id",
                    "transaction_date_after", "transaction_date_before", "created_after", "updated_after",
                    "amount_min", "amount_max", "amount", "status", "category_id", "counterparty_id",
                    "q", "type", "reference_code", "external_service_id")),
            entry("GET /v2/accounts/{account_id}/transactions/export", List.of(
                    "format", "bom", "start_date", "end_date",
                    "transaction_date_after", "transaction_date_before", "created_after", "updated_after",
                    "amount_min", "amount_max", "amount", "status", "category_id", "counterparty_id",
                    "q", "type", "reference_code", "external_service_id")),
            entry("POST /v2/accounts/{account_id}/transactions/sync", List.of("count", "cursor")),
            entry("GET /v2/accounts/{account_id}/sync_sessions", List.of("status", "limit", "offset")),
            entry("GET /v2/accounts/{account_id}/sync_sessions/{session_id}", List.of()),
            entry("POST /v2/transactions/sync", List.of("tesote_account_id", "count", "cursor")),
            entry("POST /v2/transactions/bulk", List.of(
                    "account_ids", "page", "per_page", "start_date", "end_date")),
            entry("GET /v2/transactions/search", List.of(
                    "q", "tesote_account_id", "page", "per_page", "start_date", "end_date",
                    "transaction_date_after", "transaction_date_before", "created_after", "updated_after",
                    "amount_min", "amount_max", "amount", "status", "category_id", "counterparty_id",
                    "type", "reference_code", "external_service_id")),
            entry("GET /v2/transactions/{transaction_id}", List.of()));

    private final String name;
    private final Transport.Options opts = new Transport.Options();
    private Params params = Params.of();

    private Operation(String name, String[] ids) {
        this.name = name;
        int space = name.indexOf(' ');
        opts.method = name.substring(0, space);
        opts.path = name.substring(space + 1);
        for (String id : ids) {
            if (id.isBlank()) throw new ConfigException(name + " needs an id that is not blank");
            int open = opts.path.indexOf('{');
            opts.path = opts.path.substring(0, open) + encode(id)
                    + opts.path.substring(opts.path.indexOf('}', open) + 1);
        }
    }

    /** @param ids values of the path placeholders, in order */
    public static Operation of(String name, String... ids) { return new Operation(name, ids); }

    public Operation with(Params p) { this.params = p; return this; }
    public Operation cacheTtl(Duration ttl) { opts.cacheTtl(ttl); return this; }
    public Operation idempotencyKey(String key) { opts.idempotencyKey(key); return this; }
    public Operation retrySafe(boolean safe) { opts.retrySafe(safe); return this; }

    /** Sends and reads the whole answer, which must have the key {@code expects}. */
    public <T> T read(Transport transport, String expects, Class<T> type) {
        return convert(answer(transport, expects), type);
    }

    /** Sends and reads the object the answer has under {@code key}. */
    public <T> T readFrom(Transport transport, String key, Class<T> type) {
        return convert(answer(transport, key).get(key), type);
    }

    /** Sends and returns the body as it came. */
    public Transport.RawResponse download(Transport transport) {
        return transport.requestRaw(prepare());
    }

    private JsonNode answer(Transport transport, String expects) {
        JsonNode answer = transport.request(prepare());
        if (!answer.hasNonNull(expects)) {
            throw invalid("answered without \"" + expects + "\"", null);
        }
        return answer;
    }

    private Transport.Options prepare() {
        Set<String> unknown = new LinkedHashSet<>(params.asMap().keySet());
        unknown.removeAll(PARAMETERS.get(name));
        if (!unknown.isEmpty()) {
            throw new ConfigException(name + " has no parameter " + String.join(", ", unknown)
                    + "; the API would ignore it");
        }
        if ("GET".equals(opts.method)) {
            params.asMap().forEach((key, value) -> opts.query(key, value.toString()));
            return opts;
        }
        return opts.jsonBody(params.asMap());
    }

    private <T> T convert(JsonNode node, Class<T> type) {
        try {
            return Json.MAPPER.treeToValue(node, type);
        } catch (JsonProcessingException e) {
            throw invalid("answered with a " + type.getSimpleName() + " that cannot be read", e);
        }
    }

    private TransportException invalid(String what, Throwable cause) {
        return new TransportException(name + " " + what, TransportException.INVALID_RESPONSE,
                0, null, null, null, null, null, 0, cause);
    }

    private static String encode(String segment) {
        // why: URLEncoder writes a form, where a space is a plus sign.
        return URLEncoder.encode(segment, StandardCharsets.UTF_8).replace("+", "%20");
    }
}
