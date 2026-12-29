package com.tesote.sdk;

import com.tesote.sdk.errors.ApiException;
import com.tesote.sdk.errors.ErrorDispatcher;
import com.tesote.sdk.errors.ForbiddenAccountScopeException;
import com.tesote.sdk.errors.ForbiddenActionScopeException;
import com.tesote.sdk.internal.Json;
import com.tesote.sdk.models.BulkResponse;
import com.tesote.sdk.models.CursorPagination;
import com.tesote.sdk.models.SyncSessionsPage;
import com.tesote.sdk.models.TransactionsSearchResponse;
import org.junit.jupiter.api.Test;

import java.io.IOException;
import java.util.List;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertInstanceOf;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** What version 0.2.0 took, the SDK still takes. */
class CompatibilityTest {
    private static <T> T read(String json, Class<T> type) throws IOException {
        return Json.MAPPER.readValue(json, type);
    }

    @Test
    void theModelsReadTheNamesOfEarlierVersions() throws IOException {
        BulkResponse bulk = read("{\"bulk_results\":[{\"account_id\":\"a1\"}]}", BulkResponse.class);
        assertEquals("a1", bulk.bulkResults().get(0).accountId());
        SyncSessionsPage page = read(
                "{\"sync_sessions\":[{\"id\":\"s1\"}],\"limit\":1,\"offset\":3,\"has_more\":false}",
                SyncSessionsPage.class);
        assertEquals("s1", page.syncSessions().get(0).id());
        assertFalse(page.hasMore());
        TransactionsSearchResponse found = read("{\"transactions\":[],\"total\":4}", TransactionsSearchResponse.class);
        assertEquals(4, found.total());
        assertNull(found.pagination());
    }

    @Test
    void theModelsAreBuiltAsInEarlierVersions() {
        BulkResponse.BulkResult bare = new BulkResponse.BulkResult("a1", List.of(), null);
        assertNull(bare.withHasMore().pagination());
        CursorPagination more = new CursorPagination(true, null, null, null);
        assertTrue(new BulkResponse.BulkResult("a1", List.of(), more).withHasMore().pagination().hasMore());
    }

    @Test
    void aRefusedScopeIsStillAnApiException() {
        assertInstanceOf(ForbiddenAccountScopeException.class, dispatch("FORBIDDEN_ACCOUNT_SCOPE"));
        assertInstanceOf(ForbiddenActionScopeException.class, dispatch("FORBIDDEN_ACTION_SCOPE"));
    }

    private static ApiException dispatch(String code) {
        return ErrorDispatcher.dispatch("m", code, 403, null, null, null, null, null, 1, null);
    }
}
