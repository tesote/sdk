package com.tesote.sdk;

import com.fasterxml.jackson.databind.JsonNode;
import com.tesote.sdk.errors.ApiException;
import com.tesote.sdk.errors.ConfigException;
import com.tesote.sdk.errors.ServiceUnavailableException;
import com.tesote.sdk.errors.TesoteException;
import com.tesote.sdk.errors.TimeoutException;
import com.tesote.sdk.errors.TransportException;
import com.tesote.sdk.internal.InMemoryCacheBackend;
import com.tesote.sdk.v1.V1Client;
import com.tesote.sdk.v2.SyncSessionsClient;
import com.tesote.sdk.v2.TransactionsClient;
import com.tesote.sdk.v2.V2Client;
import okhttp3.mockwebserver.MockResponse;
import okhttp3.mockwebserver.MockWebServer;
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
import java.util.concurrent.TimeUnit;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** What the transport sends again, what it caches, and which answers it refuses. */
class TransportSafetyTest {
    private MockWebServer server;

    @BeforeEach
    void setUp() throws IOException {
        server = new MockWebServer();
        server.start();
    }

    @AfterEach
    void tearDown() throws IOException { server.shutdown(); }

    private Transport.Builder builder() {
        return Transport.builder()
                .apiKey("sk_test")
                .baseUrl(server.url("/api").toString())
                .requestTimeout(Duration.ofMillis(300))
                .retryPolicy(new Transport.RetryPolicy(3, Duration.ofMillis(1), Duration.ofMillis(2), true));
    }

    private static Transport.Options post(String path) {
        Transport.Options opts = new Transport.Options();
        opts.method = "POST";
        opts.path = path;
        opts.idempotencyKey = "mine";
        return opts;
    }

    private static MockResponse json(String body) { return new MockResponse().setBody(body); }

    @ParameterizedTest
    @ValueSource(ints = {502, 503, 504})
    void postIsSentOnce(int status) {
        server.enqueue(json("{}").setResponseCode(status));
        server.enqueue(json("{}"));
        assertThrows(ApiException.class, () -> builder().build().request(post("/v2/accounts/a1/sync")));
        assertEquals(1, server.getRequestCount());
    }

    @ParameterizedTest
    @ValueSource(strings = {"DISCONNECT_AFTER_REQUEST", "NO_RESPONSE"})
    void postIsSentOnceWhenItsAnswerIsLost(SocketPolicy policy) {
        server.enqueue(new MockResponse().setSocketPolicy(policy));
        server.enqueue(json("{}"));
        assertThrows(TransportException.class,
                () -> builder().build().request(post("/v2/accounts/a1/sync")));
        assertEquals(1, server.getRequestCount());
    }

    @ParameterizedTest
    @CsvSource({"HEAD, 2", "head, 2", "post, 1", "PROPPATCH, 1", "OPTIONS, 1"})
    void onlyAReadIsSentAgainUnasked(String method, int times) {
        server.enqueue(new MockResponse().setResponseCode(503));
        server.enqueue(new MockResponse());
        Transport.Options opts = Transport.Options.get("/v2/accounts");
        opts.method = method;
        if (times == 1) assertThrows(ServiceUnavailableException.class, () -> builder().build().request(opts));
        else builder().build().request(opts);
        assertEquals(times, server.getRequestCount());
    }

    @ParameterizedTest
    @ValueSource(ints = {0, -1})
    void noAttemptAtAllIsRefused(int attempts) {
        assertThrows(ConfigException.class,
                () -> new Transport.RetryPolicy(attempts, Duration.ofMillis(1), Duration.ofMillis(2), true));
    }

    @ParameterizedTest
    @ValueSource(ints = {0, -1})
    void aPageSizeBelowOneIsRefusedBeforeAnythingIsSent(int size) {
        String url = server.url("/api").toString();
        V2Client v2 = V2Client.builder().apiKey("sk").baseUrl(url).build();
        V1Client v1 = V1Client.builder().apiKey("sk").baseUrl(url).build();
        TransactionsClient t = v2.transactions();
        TransactionsClient.ListParams filters = new TransactionsClient.ListParams().perPage(size);
        for (Executable call : List.<Executable>of(
                () -> v2.syncSessions().list("a1", new SyncSessionsClient.ListParams().limit(size)),
                () -> t.listForAccount("a1", filters),
                () -> t.search(new TransactionsClient.SearchParams().q("x").filters(filters)),
                () -> t.search(new TransactionsClient.SearchParams().q("x").limit(size)),
                () -> t.bulk(new TransactionsClient.BulkRequest().accountIds(List.of("a1")).perPage(size)),
                () -> v1.accounts().list(new com.tesote.sdk.v1.AccountsClient.ListParams().perPage(size)))) {
            assertThrows(ConfigException.class, call);
        }
        assertEquals(0, server.getRequestCount());
    }

    @Test
    void aSearchCannotHaveOneNameWithTwoValues() {
        V2Client v2 = V2Client.builder().apiKey("sk").baseUrl(server.url("/api").toString()).build();
        TransactionsClient.SearchParams both = new TransactionsClient.SearchParams().q("a")
                .filters(new TransactionsClient.ListParams().q("b"));
        assertThrows(ConfigException.class, () -> v2.transactions().search(both));
        assertEquals(0, server.getRequestCount());
    }

    @Test
    void postIsSentAgainAfter429() {
        server.enqueue(json("{\"error_code\":\"RATE_LIMIT_EXCEEDED\"}").setResponseCode(429));
        server.enqueue(json("{\"ok\":true}"));
        assertTrue(builder().build().request(post("/v2/accounts/a1/sync")).get("ok").asBoolean());
    }

    @ParameterizedTest
    @CsvSource({"QUERY_TIMEOUT, 503", "SYNC_RATE_LIMIT_EXCEEDED, 429"})
    void theseCodesAreNeverRepeated(String code, int status) {
        server.enqueue(json("{\"error_code\":\"" + code + "\"}").setResponseCode(status));
        server.enqueue(json("{}"));
        ApiException e = assertThrows(ApiException.class,
                () -> builder().build().request(Transport.Options.get("/v2/transactions/search")));
        assertEquals(code, e.errorCode());
        assertEquals(1, server.getRequestCount());
    }

    @Test
    void theTimeoutCoversTheBody() {
        server.enqueue(json("{\"accounts\":[]}").setBodyDelay(2, TimeUnit.SECONDS));
        Transport t = builder()
                .retryPolicy(new Transport.RetryPolicy(1, Duration.ofMillis(1), Duration.ofMillis(2), true))
                .build();
        assertThrows(TimeoutException.class, () -> t.request(Transport.Options.get("/v2/accounts")));
    }

    @Test
    void aSuccessBodyThatIsNotJsonRaisesAndIsNotCached() {
        server.enqueue(json("{\"accounts\":["));
        server.enqueue(json("{\"accounts\":[]}"));
        Transport t = builder().cacheBackend(new InMemoryCacheBackend()).build();
        Transport.Options opts = Transport.Options.get("/v2/accounts").cacheTtl(Duration.ofMinutes(1));
        TesoteException e = assertThrows(TransportException.class, () -> t.request(opts));
        assertEquals("INVALID_RESPONSE", e.errorCode());
        assertEquals(200, e.httpStatus());
        assertTrue(t.request(opts).get("accounts").isArray());
    }

    @Test
    void theCacheIsSeparatePerApiKeyAndBaseUrl() {
        InMemoryCacheBackend shared = new InMemoryCacheBackend();
        for (String owner : new String[] {"first", "second", "third"}) {
            server.enqueue(json("{\"owner\":\"" + owner + "\"}"));
        }
        assertEquals("first", owner(shared, "sk_test_Aa", "/api"));
        assertEquals("second", owner(shared, "sk_test_BB", "/api"));
        assertEquals("third", owner(shared, "sk_test_Aa", "/other"));
        assertEquals("first", owner(shared, "sk_test_Aa", "/api"));
    }

    private String owner(CacheBackend shared, String apiKey, String base) {
        JsonNode answer = builder().apiKey(apiKey).baseUrl(server.url(base).toString()).cacheBackend(shared).build()
                .request(Transport.Options.get("/v2/accounts").cacheTtl(Duration.ofMinutes(1)));
        return answer.get("owner").asText();
    }
}
