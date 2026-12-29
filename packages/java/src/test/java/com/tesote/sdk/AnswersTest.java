package com.tesote.sdk;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.node.ObjectNode;
import com.tesote.sdk.errors.RateLimitExceededException;
import com.tesote.sdk.errors.TesoteException;
import com.tesote.sdk.errors.TransportException;
import com.tesote.sdk.internal.InMemoryCacheBackend;
import com.tesote.sdk.internal.Json;
import com.tesote.sdk.v1.V1Client;
import com.tesote.sdk.v2.TransactionsClient;
import com.tesote.sdk.v2.V2Client;
import okhttp3.mockwebserver.Dispatcher;
import okhttp3.mockwebserver.MockResponse;
import okhttp3.mockwebserver.MockWebServer;
import okhttp3.mockwebserver.RecordedRequest;
import okhttp3.mockwebserver.SocketPolicy;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.function.Executable;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.CsvSource;
import org.junit.jupiter.params.provider.ValueSource;

import java.io.IOException;
import java.time.Duration;
import java.util.List;
import java.util.Map;

import static java.util.Map.entry;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTimeoutPreemptively;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** What a whole answer is, and that nothing less is returned or cached. */
class AnswersTest {
    private static final String ACCOUNTS = "{\"accounts\":[],\"pagination\":{\"total_pages\":0}}";
    private static final String LIST =
            "{\"transactions\":[],\"pagination\":{\"has_more\":false,\"total_count\":0}}";
    private static final String ACCOUNT = "{\"account\":{\"id\":\"a1\"}}";
    private static final String TRANSACTION = "{\"transaction\":{\"id\":\"t1\"}}";
    private static final String SYNC =
            "{\"added\":[],\"modified\":[],\"removed\":[],\"next_cursor\":null,\"has_more\":false}";

    private MockWebServer server;

    @BeforeEach
    void setUp() throws IOException {
        server = new MockWebServer();
        server.start();
    }

    @AfterEach
    void tearDown() throws IOException { server.shutdown(); }

    private void answer(String body) { server.enqueue(new MockResponse().setBody(body)); }

    private Transport.Builder transport() {
        return Transport.builder().apiKey("sk_own").baseUrl(server.url("/api").toString())
                .retryPolicy(new Transport.RetryPolicy(2, Duration.ofMillis(1), Duration.ofMillis(2), true));
    }

    private void assertUnreadable(String key, Executable call) {
        TesoteException e = assertThrows(TransportException.class, call, "without " + key);
        assertEquals("INVALID_RESPONSE", e.errorCode());
        assertTrue(e.getMessage().contains(key), e.getMessage());
    }

    @Test
    void halfAnAnswerRaises() throws Throwable {
        V1Client v1 = V1Client.builder().apiKey("sk").baseUrl(server.url("/api").toString()).build();
        V2Client v2 = V2Client.builder().apiKey("sk").baseUrl(server.url("/api").toString()).build();
        TransactionsClient t = v2.transactions();
        Map<Executable, String> reads = Map.ofEntries(
                entry(() -> v1.accounts().list(), ACCOUNTS),
                entry(() -> v1.accounts().get("a1"), ACCOUNT),
                entry(() -> v1.transactions().listForAccount("a1"), LIST),
                entry(() -> v1.transactions().get("t1"), TRANSACTION),
                entry(() -> v2.accounts().list(), ACCOUNTS),
                entry(() -> v2.accounts().get("a1"), ACCOUNT),
                entry(() -> v2.status().whoami(), "{\"client\":{\"id\":\"c1\"}}"),
                entry(() -> v2.syncSessions().list("a1"), "{\"sessions\":[]}"),
                entry(() -> t.get("t1"), TRANSACTION),
                entry(() -> t.listForAccount("a1"), LIST),
                entry(() -> t.search(new TransactionsClient.SearchParams().accountId("a1")), LIST),
                entry(() -> t.bulk(new TransactionsClient.BulkRequest().accountIds(List.of("a1"))), "{\"results\":[]}"),
                entry(() -> t.sync("a1", new TransactionsClient.SyncRequest().cursor("c0")), SYNC),
                entry(() -> t.syncLegacy(new TransactionsClient.SyncRequest().accountId("a1")), SYNC));
        for (Map.Entry<Executable, String> read : reads.entrySet()) {
            answer(read.getValue());
            read.getKey().execute();
            ObjectNode whole = (ObjectNode) Json.MAPPER.readTree(read.getValue());
            for (String key : (Iterable<String>) whole::fieldNames) {
                if (key.equals("next_cursor")) continue;
                answer(whole.deepCopy().without(key).toString());
                assertUnreadable(key, read.getKey());
                for (String wrong : wrong(key, whole.get(key))) {
                    answer(whole.deepCopy().set(key, Json.MAPPER.readTree(wrong)).toString());
                    assertUnreadable(key, read.getKey());
                }
            }
        }
    }

    /** What {@code key} must not be: neither null, nor an object for a list, nor a list for an object. */
    private static List<String> wrong(String key, JsonNode value) {
        if (value.isArray()) return List.of("null", "{}", "false", "[null]", "[[]]");
        if (key.equals("pagination")) return List.of("null", "[]", "false", "{}");
        return value.isObject() ? List.of("null", "[]", "false", "[{}]") : List.of("null");
    }

    @ParameterizedTest
    @ValueSource(strings = {"0", "-1", "\"50\"", "true"})
    void aBulkReadNeedsAPageSizeToTellAFullPage(String size) {
        V2Client v2 = V2Client.builder().apiKey("sk").baseUrl(server.url("/api").toString()).build();
        answer("{\"results\":[{\"account_id\":\"a1\",\"transactions\":[],\"pagination\":{\"per_page\":" + size + "}}]}");
        assertUnreadable("per_page", () -> v2.transactions().bulk(
                new TransactionsClient.BulkRequest().accountIds(List.of("a1"))));
    }

    @ParameterizedTest
    @ValueSource(strings = {"text/html", "text/plain", "application/json"})
    void theBodyAndNotTheMediaTypeMakesAnAnswer(String type) {
        V2Client v2 = V2Client.builder().apiKey("sk").baseUrl(server.url("/api").toString())
                .cacheBackend(new InMemoryCacheBackend()).build();
        for (String body : List.of("<html>Sign in</html>", ACCOUNTS + "<html>", ACCOUNTS)) {
            server.enqueue(new MockResponse().setHeader("Content-Type", type).setBody(body));
        }
        assertUnreadable("not JSON", () -> v2.accounts().list());
        assertUnreadable("not JSON", () -> v2.accounts().list());
        assertTrue(v2.accounts().list().accounts().isEmpty());
        assertTrue(v2.accounts().list().accounts().isEmpty());
        assertEquals(3, server.getRequestCount());
    }

    @ParameterizedTest
    @CsvSource({"account_id", "transactions", "pagination", "per_page"})
    void aBulkReadNeedsEveryKeyOfEveryAccount(String key) {
        V2Client v2 = V2Client.builder().apiKey("sk").baseUrl(server.url("/api").toString()).build();
        String entry = "{\"account_id\":\"a0\",\"transactions\":[],\"pagination\":{\"per_page\":50}}";
        answer("{\"results\":[" + entry + "," + entry.replace(key, "other") + "]}");
        assertUnreadable(key, () -> v2.transactions().bulk(
                new TransactionsClient.BulkRequest().accountIds(List.of("a0", "a1"))));
    }

    @Test
    void onlyAWholeAnswerIsCached() {
        V2Client v2 = V2Client.builder().apiKey("sk").baseUrl(server.url("/api").toString())
                .cacheBackend(new InMemoryCacheBackend()).build();
        answer("{}");
        answer(ACCOUNTS.replace("[]", "[{\"id\":\"a1\"}]"));
        assertUnreadable("accounts", () -> v2.accounts().list());
        assertEquals(1, v2.accounts().list().accounts().size());
        assertEquals(1, v2.accounts().list().accounts().size());
        assertEquals(2, server.getRequestCount());
    }

    @Test
    void anEntryThatIsNoWholeAnswerIsNotUsed() {
        InMemoryCacheBackend shared = new InMemoryCacheBackend();
        answer("{}");
        answer(ACCOUNTS);
        transport().cacheBackend(shared).build()
                .request(Transport.Options.get("/v2/accounts").cacheTtl(Duration.ofMinutes(1)));
        V2Client v2 = V2Client.builder().apiKey("sk_own").baseUrl(server.url("/api").toString())
                .cacheBackend(shared).build();
        assertTrue(v2.accounts().list().accounts().isEmpty());
        assertEquals(2, server.getRequestCount());
    }

    @Test
    void aMutationInvalidatesTheCacheAlsoWhenItsAnswerCannotBeRead() {
        Transport t = transport().cacheBackend(new InMemoryCacheBackend()).build();
        Transport.Options read = Transport.Options.get("/v2/accounts/a1").cacheTtl(Duration.ofMinutes(1));
        Transport.Options mutation = new Transport.Options();
        mutation.method = "PATCH";
        mutation.path = "/v2/accounts/a1";
        answer("{\"n\":1}");
        answer("{\"message\":");
        answer("{\"n\":2}");
        t.request(read);
        assertUnreadable("JSON", () -> t.request(mutation));
        assertEquals(2, t.request(read).get("n").asInt());
    }

    @Test
    void theCacheIsSeparatePerCredentialSent() {
        server.setDispatcher(new Dispatcher() {
            @Override
            public MockResponse dispatch(RecordedRequest request) {
                return new MockResponse()
                        .setBody("{\"sent\":\"" + request.getHeaders().values("Authorization") + "\"}");
            }
        });
        Transport t = transport().cacheBackend(new InMemoryCacheBackend()).build();
        assertEquals("[Bearer sk_own]", sent(t, null));
        assertEquals("[Bearer sk_first]", sent(t, Map.of("Authorization", "Bearer sk_first")));
        assertEquals("[Bearer sk_second]", sent(t, Map.of("authorization", "Bearer sk_second")));
        assertEquals("[Bearer sk_first]", sent(t, Map.of("AUTHORIZATION", "Bearer sk_first")));
        assertEquals("[Bearer sk_own]", sent(t, null));
    }

    private static String sent(Transport t, Map<String, String> headers) {
        Transport.Options opts = Transport.Options.get("/v2/accounts").cacheTtl(Duration.ofMinutes(1));
        opts.extraHeaders = headers;
        return t.request(opts).get("sent").asText();
    }

    @ParameterizedTest
    @CsvSource({"61, ''", "99999999999999999999, ''", "'', 3600", "'', 99999999999999999999", "'', 1e999"})
    void aLongRetryAfterIsNotWaitedFor(String header, String inBody) {
        MockResponse limited = new MockResponse().setResponseCode(429).setBody("{\"error_code\":\"RATE_LIMIT_EXCEEDED\""
                + (inBody.isEmpty() ? "" : ",\"retry_after\":" + inBody) + "}");
        if (!header.isEmpty()) limited.setHeader("Retry-After", header);
        server.enqueue(limited);
        answer("{}");
        TesoteException e = assertTimeoutPreemptively(Duration.ofSeconds(5), () -> assertThrows(
                RateLimitExceededException.class, () -> transport().build().request(Transport.Options.get("/v2/accounts"))));
        assertTrue(e.retryAfter() > 60);
        assertEquals(1, server.getRequestCount());
    }

    @ParameterizedTest
    @CsvSource({"1, 1000, 1900", "0.4, 400, 900"})
    void aShortRetryAfterIsWaitedForInFull(String header, long atLeast, long lessThan) {
        server.enqueue(new MockResponse().setResponseCode(429).setHeader("Retry-After", header).setBody("{}"));
        answer("{}");
        long start = System.nanoTime();
        transport().build().request(Transport.Options.get("/v2/accounts"));
        long waited = Duration.ofNanos(System.nanoTime() - start).toMillis();
        assertTrue(waited >= atLeast && waited < lessThan, "waited " + waited + " ms");
    }

    @Test
    void retryAfterOfAnExceptionIsWholeSeconds() {
        server.enqueue(new MockResponse().setResponseCode(422).setHeader("Retry-After", "0.4").setBody("{}"));
        TesoteException e = assertThrows(TesoteException.class,
                () -> transport().build().request(Transport.Options.get("/v2/accounts")));
        assertEquals(1, e.retryAfter());
    }

    @Test
    void aMutationGoesOverADroppedConnectionOnce() {
        answer("{}");
        server.enqueue(new MockResponse().setSocketPolicy(SocketPolicy.DISCONNECT_AFTER_REQUEST));
        answer("{}");
        Transport t = transport().build();
        t.request(Transport.Options.get("/status"));
        Transport.Options mutation = new Transport.Options().jsonBody(Map.of("count", 1));
        mutation.method = "POST";
        mutation.path = "/v2/transactions/sync";
        assertThrows(TransportException.class, () -> t.request(mutation));
        assertEquals(2, server.getRequestCount());
    }
}
