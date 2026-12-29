package com.tesote.sdk.v2;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.tesote.sdk.internal.Operation;
import com.tesote.sdk.models.TransactionsExport;
import com.tesote.sdk.v1.V1Client;
import okhttp3.mockwebserver.MockResponse;
import okhttp3.mockwebserver.MockWebServer;
import okhttp3.mockwebserver.RecordedRequest;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.function.ThrowingConsumer;

import java.io.IOException;
import java.lang.reflect.Field;
import java.lang.reflect.Modifier;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.TreeMap;
import java.util.TreeSet;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** Every option of every method reaches the wire under its name, and nothing else does. */
class OptionsTest {
    private static final String ANY_ANSWER = "{\"accounts\":[],\"transactions\":[],\"pagination\":{\"has_more\":false,\"total_count\":0,\"total_pages\":0},\"sessions\":[],"
            + "\"results\":[],\"added\":[],\"modified\":[],\"removed\":[],\"has_more\":false,\"sync_session_id\":\"s1\"}";
    // Second names of page and perPage, and what an export and a search refuse.
    private static final Set<String> PAIR = Set.of("limit", "offset", "includeRunningBalance");
    private static final Set<String> CURSORS =
            Set.of("limit", "offset", "scope", "transactionsAfterId", "transactionsBeforeId");
    private static final Set<String> PAGES =
            Set.of("page", "perPage", "scope", "transactionsAfterId", "transactionsBeforeId");

    private MockWebServer server;
    private V1Client v1;
    private V2Client v2;

    @BeforeEach
    void setUp() throws IOException {
        server = new MockWebServer();
        server.start();
        v1 = V1Client.builder().apiKey("sk").baseUrl(server.url("/api").toString()).build();
        v2 = V2Client.builder().apiKey("sk").baseUrl(server.url("/api").toString()).build();
    }

    @AfterEach
    void tearDown() throws IOException { server.shutdown(); }

    /**
     * Sets every public field, also one that is added later: a text to its own name on the
     * wire, a number to 1.
     */
    private static <T> T filled(T options, Set<String> without) throws IllegalAccessException {
        for (Field field : options.getClass().getFields()) {
            String name = field.getName();
            if (without.contains(name) || Modifier.isStatic(field.getModifiers())) continue;
            Class<?> type = field.getType();
            if (type == String.class) field.set(options, name.replaceAll("([A-Z])", "_$1").toLowerCase());
            else if (type == Integer.class) field.set(options, 1);
            else if (type == Boolean.class) field.set(options, true);
            else if (type == List.class) field.set(options, List.of("a1"));
            else if (type == TransactionsExport.Format.class) field.set(options, TransactionsExport.Format.CSV);
            else filled(field.get(options), without);
        }
        return options;
    }

    private Map<String, ThrowingConsumer<Void>> calls() {
        TransactionsClient t = v2.transactions();
        Set<String> all = Set.of();
        return Map.ofEntries(
                Map.entry("GET /v1/accounts", x -> v1.accounts().list(
                        filled(new com.tesote.sdk.v1.AccountsClient.ListParams(), all))),
                Map.entry("GET /v1/accounts/{account_id}/transactions", x -> v1.transactions().listForAccount("a1",
                        filled(new com.tesote.sdk.v1.TransactionsClient.ListParams(), all))),
                Map.entry("GET /v2/accounts", x -> v2.accounts().list(filled(new AccountsClient.ListParams(), all))),
                Map.entry("POST /v2/accounts/{account_id}/sync", x -> v2.accounts().sync("a1", "mine")),
                Map.entry("GET /v2/accounts/{account_id}/transactions", x -> t.listForAccount("a1",
                        filled(new TransactionsClient.ListParams(), all))),
                Map.entry("GET /v2/accounts/{account_id}/transactions/export", x -> t.export("a1",
                        filled(new TransactionsClient.ExportParams(), PAGES))),
                Map.entry("POST /v2/accounts/{account_id}/transactions/sync", x -> t.sync("account_id",
                        filled(new TransactionsClient.SyncRequest(), PAIR))),
                Map.entry("GET /v2/accounts/{account_id}/sync_sessions", x -> v2.syncSessions().list("a1",
                        filled(new SyncSessionsClient.ListParams(), all))),
                Map.entry("POST /v2/transactions/sync", x -> t.syncLegacy(
                        filled(new TransactionsClient.SyncRequest(), PAIR))),
                Map.entry("POST /v2/transactions/bulk", x -> t.bulk(
                        filled(new TransactionsClient.BulkRequest(), PAIR))),
                Map.entry("GET /v2/transactions/search", x -> t.search(
                        filled(new TransactionsClient.SearchParams(), CURSORS))));
    }

    private static Map<String, String> wire(RecordedRequest request) throws IOException {
        Map<String, String> found = new TreeMap<>();
        if ("GET".equals(request.getMethod())) {
            request.getRequestUrl().queryParameterNames()
                    .forEach(name -> found.put(name, request.getRequestUrl().queryParameter(name)));
            return found;
        }
        JsonNode body = new ObjectMapper().readTree(request.getBody().readUtf8());
        body.fieldNames().forEachRemaining(name -> found.put(name, body.get(name).asText()));
        return found;
    }

    @Test
    void everyOptionIsSentUnderItsName() throws Throwable {
        for (Map.Entry<String, List<String>> operation : Operation.PARAMETERS.entrySet()) {
            ThrowingConsumer<Void> call = calls().get(operation.getKey());
            if (call == null) {
                assertTrue(operation.getValue().isEmpty(), operation.getKey() + " has parameters and no call here");
                continue;
            }
            server.enqueue(new MockResponse().setBody(ANY_ANSWER));
            call.accept(null);
            RecordedRequest request = server.takeRequest();
            Map<String, String> sent = wire(request);
            assertEquals(new TreeSet<>(operation.getValue()), sent.keySet(), operation.getKey());
            sent.forEach((name, value) -> assertTrue(
                    List.of(name.replace("tesote_", ""), "1", "true", "csv", "").contains(value),
                    operation.getKey() + ": " + name + " has the value of " + value));
            if ("POST".equals(request.getMethod())) assertNotNull(request.getHeader("Idempotency-Key"));
        }
    }
}
