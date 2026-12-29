package com.tesote.sdk.v2;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.tesote.sdk.Transport;
import com.tesote.sdk.errors.ConfigException;
import com.tesote.sdk.models.AccountSyncResponse;
import com.tesote.sdk.models.BulkResponse;
import com.tesote.sdk.models.SyncTransactionsResponse;
import com.tesote.sdk.models.Transaction;
import com.tesote.sdk.models.TransactionsSearchResponse;
import okhttp3.mockwebserver.MockResponse;
import okhttp3.mockwebserver.MockWebServer;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

import java.io.IOException;
import java.util.List;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** Every field the API sends and every filter it reads has a place in the SDK. */
class V2FieldsTest {
    private MockWebServer server;
    private V2Client client;

    @BeforeEach
    void setUp() throws IOException {
        server = new MockWebServer();
        server.start();
        client = V2Client.builder().apiKey("sk_test").baseUrl(server.url("/api").toString()).build();
    }

    @AfterEach
    void tearDown() throws IOException { server.shutdown(); }

    private void answer(String body) { server.enqueue(new MockResponse().setBody(body)); }

    private JsonNode body() throws Exception {
        return new ObjectMapper().readTree(server.takeRequest().getBody().readUtf8());
    }

    @Test
    void search() throws Exception {
        answer(V2ContractTest.SEARCH);
        TransactionsSearchResponse found = client.transactions().search(new TransactionsClient.SearchParams()
                .filters(new TransactionsClient.ListParams().externalServiceId("R1")));
        assertEquals("/api/v2/transactions/search?external_service_id=R1", server.takeRequest().getPath());
        assertEquals(new TransactionsSearchResponse.Pagination(3, 25, 9, 10000, true), found.pagination());
        Transaction transaction = found.transactions().get(0);
        assertEquals("branch 7", transaction.data().description2());
        assertEquals(new Transaction.Counterparty("Acme", "c-1", "a@example.test"), transaction.counterparty());
    }

    @Test
    void list() {
        answer("{\"total\":10000,\"total_capped\":true,\"transactions\":[],\"pagination\":{\"has_more\":false,\"total_count\":0,\"total_pages\":0}}");
        assertTrue(client.transactions().listForAccount("a1").totalCapped());
    }

    @Test
    void bulk() throws Exception {
        answer("{\"results\":[{\"account_id\":\"a1\",\"total\":1,\"transactions\":[" + V2ContractTest.TRANSACTION + "],"
                + "\"pagination\":{\"current_page\":1,\"per_page\":2,\"total_pages\":6,\"total_count\":12}}]}");
        BulkResponse.BulkResult result = client.transactions().bulk(new TransactionsClient.BulkRequest()
                .accountIds(List.of("a1")).startDate("2026-01-01").endDate("2026-01-31")).bulkResults().get(0);
        assertEquals("{\"account_ids\":[\"a1\"],\"start_date\":\"2026-01-01\",\"end_date\":\"2026-01-31\"}",
                body().toString());
        assertEquals(1, result.total());
        assertEquals(6, result.pagination().totalPages());
    }

    @Test
    void sync() throws Exception {
        answer(V2ContractTest.SYNC);
        SyncTransactionsResponse page = client.transactions().syncLegacy(
                new TransactionsClient.SyncRequest().accountId("a1").cursor("c0"));
        assertEquals("{\"tesote_account_id\":\"a1\",\"cursor\":\"c0\"}", body().toString());
        assertEquals("c0", page.cursorUsed());
        assertEquals("stored", page.cursorResolvedFrom());
        assertEquals("branch 7", page.added().get(0).description2());
        assertEquals("outgoing", page.added().get(0).intercompanyTransfer().direction());
        assertThrows(ConfigException.class, () -> client.transactions().sync("a2",
                new TransactionsClient.SyncRequest().accountId("a1")));
    }

    @Test
    void accountSync() {
        answer("{\"sync_session_id\":\"s1\",\"balance_sync\":{\"status\":\"started\"}}");
        assertEquals(new AccountSyncResponse.BalanceSync("started"), client.accounts().sync("a1").balanceSync());
    }

    @Test
    void syncSessions() {
        answer("{\"total\":1,\"sessions\":[{\"id\":\"s1\"}]}");
        assertEquals(1, client.syncSessions().list("a1").total());
    }

    @Test
    void export() throws Exception {
        answer("id");
        client.transactions().export("a1", new TransactionsClient.ExportParams().bom(true));
        assertEquals("/api/v2/accounts/a1/transactions/export?bom=true", server.takeRequest().getPath());
    }

    @Test
    void retrySafeSendsAPostAgain() {
        server.enqueue(new MockResponse().setResponseCode(503));
        answer("{\"ok\":true}");
        Transport.Options opts = new Transport.Options().retrySafe(true);
        opts.method = "POST";
        opts.path = "/v2/transactions/bulk";
        assertTrue(client.transport().request(opts).get("ok").asBoolean());
    }
}
