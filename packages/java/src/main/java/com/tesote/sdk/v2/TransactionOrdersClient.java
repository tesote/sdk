package com.tesote.sdk.v2;

import com.tesote.sdk.Transport;
import com.tesote.sdk.errors.EndpointRemovedException;
import com.tesote.sdk.models.OffsetPage;
import com.tesote.sdk.models.TransactionOrder;

import java.util.Map;

/**
 * Every method throws {@link EndpointRemovedException}.
 *
 * @deprecated the API no longer has these endpoints, and no others replace them.
 */
@Deprecated
public final class TransactionOrdersClient {
    public TransactionOrdersClient(Transport transport) {}

    public OffsetPage<TransactionOrder> list(String accountId) { throw removed("list"); }

    public OffsetPage<TransactionOrder> list(String accountId, ListParams params) { throw removed("list"); }

    public TransactionOrder get(String accountId, String orderId) { throw removed("get"); }

    public TransactionOrder create(String accountId, CreateRequest request) { throw removed("create"); }

    public TransactionOrder submit(String accountId, String orderId) { throw removed("submit"); }

    public TransactionOrder submit(String accountId, String orderId, String token) { throw removed("submit"); }

    public TransactionOrder cancel(String accountId, String orderId) { throw removed("cancel"); }

    private static EndpointRemovedException removed(String method) {
        return new EndpointRemovedException("transactionOrders." + method
                + ": the API no longer has this endpoint, and no other replaces it");
    }

    public static final class ListParams {
        public Integer limit;
        public Integer offset;
        public String status;
        public String createdAfter;
        public String createdBefore;
        public String batchId;

        public ListParams limit(int v) { this.limit = v; return this; }
        public ListParams offset(int v) { this.offset = v; return this; }
        public ListParams status(String v) { this.status = v; return this; }
        public ListParams createdAfter(String v) { this.createdAfter = v; return this; }
        public ListParams createdBefore(String v) { this.createdBefore = v; return this; }
        public ListParams batchId(String v) { this.batchId = v; return this; }
    }

    /** Body for {@link #create(String, CreateRequest)}. */
    public static final class CreateRequest {
        public String destinationPaymentMethodId;
        public Beneficiary beneficiary;
        public String amount;
        public String currency;
        public String description;
        public String scheduledFor;
        public String idempotencyKey;
        public Map<String, Object> metadata;

        public CreateRequest destinationPaymentMethodId(String v) {
            this.destinationPaymentMethodId = v; return this;
        }
        public CreateRequest beneficiary(Beneficiary v) { this.beneficiary = v; return this; }
        public CreateRequest amount(String v) { this.amount = v; return this; }
        public CreateRequest currency(String v) { this.currency = v; return this; }
        public CreateRequest description(String v) { this.description = v; return this; }
        public CreateRequest scheduledFor(String v) { this.scheduledFor = v; return this; }
        public CreateRequest idempotencyKey(String v) { this.idempotencyKey = v; return this; }
        public CreateRequest metadata(Map<String, Object> v) { this.metadata = v; return this; }
    }

    /** Inline beneficiary (creates a payment method server-side on first use). */
    public static final class Beneficiary {
        public String name;
        public String bankCode;
        public String accountNumber;
        public String identificationType;
        public String identificationNumber;

        public Beneficiary name(String v) { this.name = v; return this; }
        public Beneficiary bankCode(String v) { this.bankCode = v; return this; }
        public Beneficiary accountNumber(String v) { this.accountNumber = v; return this; }
        public Beneficiary identificationType(String v) { this.identificationType = v; return this; }
        public Beneficiary identificationNumber(String v) { this.identificationNumber = v; return this; }
    }
}
