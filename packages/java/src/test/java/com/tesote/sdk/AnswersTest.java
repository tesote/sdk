package com.tesote.sdk;

import com.tesote.sdk.errors.RateLimitExceededException;
import com.tesote.sdk.errors.TesoteException;
import com.tesote.sdk.errors.TransportException;
import com.tesote.sdk.internal.InMemoryCacheBackend;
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

import java.io.IOException;
import java.time.Duration;
import java.util.List;
import java.util.Map;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTimeoutPreemptively;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** What a whole answer is, and that nothing less is returned or cached. */
class AnswersTest {
    private static final String ACCOUNTS = "{\"accounts\":[],\"pagination\":{}}";
    private static final String LIST = "{\"transactions\":[],\"pagination\":{}}";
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
        Map<Executable, String> reads = Map.of(
                () -> v1.accounts().list(), ACCOUNTS,
                () -> v1.transactions().listForAccount("a1"), LIST,
                () -> v2.accounts().list(), ACCOUNTS,
                () -> t.listForAccount("a1"), LIST,
                () -> t.search(new TransactionsClient.SearchParams().accountId("a1")), LIST,
                () -> t.sync("a1", new TransactionsClient.SyncRequest().cursor("c0")), SYNC,
                () -> t.syncLegacy(new TransactionsClient.SyncRequest().accountId("a1")), SYNC);
        for (Map.Entry<Executable, String> read : reads.entrySet()) {
            answer(read.getValue());
            read.getKey().execute();
            for (String key : keys(read.getValue())) {
                answer(read.getValue().replace("\"" + key + "\"", "\"other\""));
                assertUnreadable(key, read.getKey());
            }
        }
    }

    private static List<String> keys(String answer) {
        return List.of("accounts", "transactions", "pagination", "added", "modified", "removed", "has_more").stream()
                .filter(key -> answer.contains("\"" + key + "\"")).toList();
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
        answer("{\"accounts\":[{\"id\":\"a1\"}],\"pagination\":{}}");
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

    @Test
    void aShortRetryAfterIsWaitedForInFull() {
        server.enqueue(new MockResponse().setResponseCode(429).setHeader("Retry-After", "1").setBody("{}"));
        answer("{}");
        long start = System.nanoTime();
        transport().build().request(Transport.Options.get("/v2/accounts"));
        assertTrue(Duration.ofNanos(System.nanoTime() - start).toMillis() >= 1000);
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
