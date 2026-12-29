package com.tesote.sdk.v2;

import com.tesote.sdk.Transport;
import com.tesote.sdk.errors.EndpointRemovedException;
import com.tesote.sdk.models.BatchActionResponse;
import com.tesote.sdk.models.BatchCreateResponse;
import com.tesote.sdk.models.BatchSummary;

import java.util.ArrayList;
import java.util.List;

/**
 * Every method throws {@link EndpointRemovedException}.
 *
 * @deprecated the API no longer has these endpoints, and no others replace them.
 */
@Deprecated
public final class BatchesClient {
    public BatchesClient(Transport transport) {}

    public BatchCreateResponse create(String accountId, CreateRequest request) { throw removed("create"); }

    public BatchSummary show(String accountId, String batchId) { throw removed("show"); }

    public BatchActionResponse approve(String accountId, String batchId) { throw removed("approve"); }

    public BatchActionResponse submit(String accountId, String batchId) { throw removed("submit"); }

    public BatchActionResponse submit(String accountId, String batchId, String token) { throw removed("submit"); }

    public BatchActionResponse cancel(String accountId, String batchId) { throw removed("cancel"); }

    private static EndpointRemovedException removed(String method) {
        return new EndpointRemovedException("batches." + method
                + ": the API no longer has this endpoint, and no other replaces it");
    }

    public static final class CreateRequest {
        public List<TransactionOrdersClient.CreateRequest> orders = new ArrayList<>();

        public CreateRequest orders(List<TransactionOrdersClient.CreateRequest> v) {
            this.orders = v; return this;
        }

        public CreateRequest add(TransactionOrdersClient.CreateRequest order) {
            this.orders.add(order); return this;
        }
    }
}
