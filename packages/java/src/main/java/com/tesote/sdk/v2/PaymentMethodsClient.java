package com.tesote.sdk.v2;

import com.tesote.sdk.Transport;
import com.tesote.sdk.errors.EndpointRemovedException;
import com.tesote.sdk.models.OffsetPage;
import com.tesote.sdk.models.PaymentMethod;

import java.util.Map;

/**
 * Every method throws {@link EndpointRemovedException}.
 *
 * @deprecated the API no longer has these endpoints, and no others replace them.
 */
@Deprecated
public final class PaymentMethodsClient {
    public PaymentMethodsClient(Transport transport) {}

    public OffsetPage<PaymentMethod> list() { throw removed("list"); }

    public OffsetPage<PaymentMethod> list(ListParams params) { throw removed("list"); }

    public PaymentMethod get(String id) { throw removed("get"); }

    public PaymentMethod create(CreateRequest request) { throw removed("create"); }

    public PaymentMethod update(String id, UpdateRequest request) { throw removed("update"); }

    public void delete(String id) { throw removed("delete"); }

    private static EndpointRemovedException removed(String method) {
        return new EndpointRemovedException("paymentMethods." + method
                + ": the API no longer has this endpoint, and no other replaces it");
    }

    public static final class ListParams {
        public Integer limit;
        public Integer offset;
        public String methodType;
        public String currency;
        public String counterpartyId;
        public Boolean verified;

        public ListParams limit(int v) { this.limit = v; return this; }
        public ListParams offset(int v) { this.offset = v; return this; }
        public ListParams methodType(String v) { this.methodType = v; return this; }
        public ListParams currency(String v) { this.currency = v; return this; }
        public ListParams counterpartyId(String v) { this.counterpartyId = v; return this; }
        public ListParams verified(boolean v) { this.verified = v; return this; }
    }

    /** Body for {@link #create(CreateRequest)}. */
    public static final class CreateRequest {
        public String methodType;
        public String currency;
        public String label;
        public String counterpartyId;
        public Counterparty counterparty;
        public Map<String, Object> details;

        public CreateRequest methodType(String v) { this.methodType = v; return this; }
        public CreateRequest currency(String v) { this.currency = v; return this; }
        public CreateRequest label(String v) { this.label = v; return this; }
        public CreateRequest counterpartyId(String v) { this.counterpartyId = v; return this; }
        public CreateRequest counterparty(Counterparty v) { this.counterparty = v; return this; }
        public CreateRequest details(Map<String, Object> v) { this.details = v; return this; }
    }

    /** Body for {@link #update(String, UpdateRequest)}; same shape as create, all optional. */
    public static final class UpdateRequest {
        public String methodType;
        public String currency;
        public String label;
        public String counterpartyId;
        public Counterparty counterparty;
        public Map<String, Object> details;

        public UpdateRequest methodType(String v) { this.methodType = v; return this; }
        public UpdateRequest currency(String v) { this.currency = v; return this; }
        public UpdateRequest label(String v) { this.label = v; return this; }
        public UpdateRequest counterpartyId(String v) { this.counterpartyId = v; return this; }
        public UpdateRequest counterparty(Counterparty v) { this.counterparty = v; return this; }
        public UpdateRequest details(Map<String, Object> v) { this.details = v; return this; }
    }

    public static final class Counterparty {
        public String name;

        public Counterparty name(String v) { this.name = v; return this; }
    }
}
