package com.tesote.sdk.v2;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.tesote.sdk.Transport;
import com.tesote.sdk.errors.ApiException;
import com.tesote.sdk.errors.ConfigException;
import com.tesote.sdk.errors.EndpointRemovedException;
import com.tesote.sdk.errors.TransportException;
import com.tesote.sdk.models.BulkResponse;
import com.tesote.sdk.models.SyncSessionsPage;
import com.tesote.sdk.models.TransactionsSearchResponse;
import com.tesote.sdk.v1.V1Client;
import okhttp3.HttpUrl;
import okhttp3.mockwebserver.MockResponse;
import okhttp3.mockwebserver.MockWebServer;
import okhttp3.mockwebserver.RecordedRequest;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.function.Executable;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.NullSource;
import org.junit.jupiter.params.provider.ValueSource;

import java.io.IOException;
import java.time.Duration;
import java.util.List;
import java.util.Map;
import java.util.TreeMap;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** Request and answer shapes of the API, as spec/v1.openapi.yaml and spec/v2.openapi.yaml have them. */
class V2ContractTest {
    static final String SYNC = "{\"added\":[{\"transaction_id\":\"t1\",\"description_2\":\"branch 7\","
            + "\"intercompany_transfer\":{\"id\":\"i1\",\"status\":\"paired\",\"direction\":\"outgoing\"}}],"
            + "\"modified\":[],\"removed\":[],\"next_cursor\":null,\"has_more\":false,"
            + "\"cursor_used\":\"c0\",\"cursor_resolved_from\":\"stored\"}";
    static final String TRANSACTION = "{\"id\":\"t1\",\"status\":\"posted\","
            + "\"data\":{\"amount_cents\":100,\"currency\":\"VES\",\"description_2\":\"branch 7\"},"
            + "\"counterparty\":{\"name\":\"Acme\",\"external_identifier\":\"c-1\",\"email\":\"a@example.test\"}}";
    static final String SEARCH = "{\"transactions\":[" + TRANSACTION + "],"
            + "\"pagination\":{\"page\":3,\"per_page\":25,\"total_pages\":9,\"total_count\":10000,\"total_capped\":true}}";

    private MockWebServer server;
    private V2Client client;

    @BeforeEach
    void setUp() throws IOException {
        server = new MockWebServer();
        server.start();
        client = V2Client.builder()
                .apiKey("sk_test")
                .baseUrl(server.url("/api").toString())
                .retryPolicy(new Transport.RetryPolicy(2, Duration.ofMillis(1), Duration.ofMillis(2), true))
                .build();
    }

    @AfterEach
    void tearDown() throws IOException { server.shutdown(); }

    private void answer(int status, String body) {
        server.enqueue(new MockResponse().setResponseCode(status).setBody(body));
    }

    private Map<String, String> query() throws InterruptedException {
        HttpUrl url = server.takeRequest().getRequestUrl();
        Map<String, String> found = new TreeMap<>();
        for (String name : url.queryParameterNames()) found.put(name, url.queryParameter(name));
        return found;
    }

    private JsonNode body() throws Exception {
        RecordedRequest request = server.takeRequest();
        return new ObjectMapper().readTree(request.getBody().readUtf8());
    }

    private static TransactionsClient.SearchParams search() {
        return new TransactionsClient.SearchParams().q("coffee");
    }

    private static TransactionsClient.ListParams filter() { return new TransactionsClient.ListParams(); }

    @Test
    void searchSendsTheNamesTheApiReads() throws Exception {
        answer(200, SEARCH);
        TransactionsSearchResponse found =
                client.transactions().search(search().accountId("a1").limit(25).offset(50));
        assertEquals(Map.of("q", "coffee", "tesote_account_id", "a1", "per_page", "25", "page", "3"), query());
        assertEquals(10000, found.total());
    }

    @Test
    void searchRaisesBeforeSending() {
        List<TransactionsClient.SearchParams> misread = List.of(
                search().limit(20).offset(30),
                search().limit(251),
                search().limit(0),
                search().limit(20).filters(filter().page(2)),
                search().filters(filter().transactionsAfterId("t1")),
                search().filters(filter().scope("all")));
        for (TransactionsClient.SearchParams params : misread) {
            assertRaisesBeforeSending(ConfigException.class, () -> client.transactions().search(params));
        }
    }

    private void assertRaisesBeforeSending(Class<? extends Throwable> type, Executable call) {
        answer(200, SEARCH);
        assertThrows(type, call);
        assertEquals(0, server.getRequestCount());
    }

    @Test
    void bulkReadsResults() {
        String page = "{\"results\":[{\"account_id\":\"a1\",\"total\":1,\"transactions\":[%s],"
                + "\"pagination\":{\"current_page\":1,\"per_page\":2,\"total_pages\":6,\"total_count\":12}}]}";
        answer(200, page.formatted(TRANSACTION + "," + TRANSACTION));
        answer(200, page.formatted(TRANSACTION));
        TransactionsClient.BulkRequest request = new TransactionsClient.BulkRequest().accountIds(List.of("a1")).perPage(2);

        BulkResponse full = client.transactions().bulk(request);
        assertEquals(2, full.bulkResults().get(0).transactions().size());
        assertTrue(full.bulkResults().get(0).pagination().hasMore());
        BulkResponse last = client.transactions().bulk(request);
        assertFalse(last.bulkResults().get(0).pagination().hasMore());
    }

    @Test
    void bulkSendsLimitAndOffsetAsAPageAndIsSentAgain() throws Exception {
        answer(503, "{}");
        answer(200, "{\"results\":[]}");
        client.transactions().bulk(new TransactionsClient.BulkRequest().accountIds(List.of("a1")).limit(10).offset(10));
        server.takeRequest();
        assertEquals("{\"account_ids\":[\"a1\"],\"page\":2,\"per_page\":10}", sorted(body()));
    }

    private static String sorted(JsonNode node) throws IOException {
        ObjectMapper mapper = new ObjectMapper();
        return mapper.writeValueAsString(mapper.treeToValue(node, TreeMap.class));
    }

    @ParameterizedTest
    @NullSource
    @ValueSource(strings = {"", " ", "now"})
    void syncWithoutItsOwnCursorIsSentOnce(String cursor) {
        answer(503, "{}");
        answer(200, SYNC);
        assertThrows(ApiException.class,
                () -> client.transactions().sync("a1", new TransactionsClient.SyncRequest().cursor(cursor)));
        assertEquals(1, server.getRequestCount());
    }

    @Test
    void syncWithItsOwnCursorIsSentAgain() {
        answer(503, "{}");
        answer(200, SYNC);
        client.transactions().sync("a1", new TransactionsClient.SyncRequest().cursor("c0"));
        assertEquals(2, server.getRequestCount());
    }

    @Test
    void raisesOnWhatTheApiWouldIgnoreOrMiss() {
        TransactionsClient t = client.transactions();
        assertRaisesBeforeSending(ConfigException.class,
                () -> t.syncLegacy(new TransactionsClient.SyncRequest().count(10)));
        assertRaisesBeforeSending(ConfigException.class,
                () -> t.sync("a1", new TransactionsClient.SyncRequest().includeRunningBalance(true)));
        assertRaisesBeforeSending(ConfigException.class,
                () -> t.export("a1", new TransactionsClient.ExportParams().filters(filter().page(2))));
        assertRaisesBeforeSending(ConfigException.class,
                () -> t.export("a1", new TransactionsClient.ExportParams().filters(filter().scope("all"))));
        assertRaisesBeforeSending(ConfigException.class, () -> client.accounts().get(""));
    }

    @Test
    void singleRecordsAreReadFromTheirEnvelope() {
        for (int i = 0; i < 2; i++) {
            answer(200, "{\"account\":{\"id\":\"a1\",\"name\":\"Main\"}}");
            answer(200, "{\"transaction\":" + TRANSACTION + "}");
        }
        assertEquals("Main", client.accounts().get("a1").name());
        assertEquals("t1", client.transactions().get("t1").id());
        V1Client v1 = V1Client.builder().apiKey("sk_test").baseUrl(server.url("/api").toString()).build();
        assertEquals("Main", v1.accounts().get("a1").name());
        assertEquals("t1", v1.transactions().get("t1").id());
    }

    @Test
    void anAnswerWithoutItsKeyRaises() {
        List<Executable> calls = List.of(
                () -> client.transactions().bulk(new TransactionsClient.BulkRequest().accountIds(List.of("a1"))),
                () -> client.transactions().get("t1"),
                () -> client.transactions().listForAccount("a1"),
                () -> client.accounts().get("a1"),
                () -> client.accounts().list(),
                () -> client.syncSessions().list("a1"));
        for (Executable call : calls) {
            answer(200, "{\"id\":\"a1\",\"something\":[]}");
            assertEquals("INVALID_RESPONSE", assertThrows(TransportException.class, call).errorCode());
        }
    }

    @Test
    void syncSessionsReadsSessions() {
        answer(200, "{\"total\":2,\"sessions\":[{\"id\":\"s1\"},{\"id\":\"s2\",\"performance\":"
                + "{\"total_duration\":90,\"complexity_score\":\"1.5\",\"sync_speed_score\":null}}]}");
        SyncSessionsPage page = client.syncSessions().list("a1",
                new SyncSessionsClient.ListParams().limit(2).offset(4));
        assertEquals(2, page.syncSessions().size());
        assertEquals(1.5, page.syncSessions().get(1).performance().complexityScore());
        assertEquals(2, page.limit());
        assertEquals(4, page.offset());
        assertTrue(page.hasMore());
    }

    @Test
    @SuppressWarnings("deprecation")
    void removedEndpointsRaiseWithoutARequest() {
        TransactionOrdersClient orders = client.transactionOrders();
        BatchesClient batches = client.batches();
        PaymentMethodsClient methods = client.paymentMethods();
        List<Executable> calls = List.of(
                () -> orders.list("a1"),
                () -> orders.get("a1", "o1"),
                () -> orders.create("a1", new TransactionOrdersClient.CreateRequest()),
                () -> orders.submit("a1", "o1"),
                () -> orders.submit("a1", "o1", "123"),
                () -> orders.cancel("a1", "o1"),
                () -> batches.create("a1", new BatchesClient.CreateRequest()),
                () -> batches.show("a1", "b1"),
                () -> batches.approve("a1", "b1"),
                () -> batches.submit("a1", "b1"),
                () -> batches.cancel("a1", "b1"),
                () -> methods.list(),
                () -> methods.get("p1"),
                () -> methods.create(new PaymentMethodsClient.CreateRequest()),
                () -> methods.update("p1", new PaymentMethodsClient.UpdateRequest()),
                () -> methods.delete("p1"));
        for (Executable call : calls) assertRaisesBeforeSending(EndpointRemovedException.class, call);
    }
}
