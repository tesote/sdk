package com.tesote.sdk.models;

import com.fasterxml.jackson.annotation.JsonIgnoreProperties;
import com.fasterxml.jackson.annotation.JsonProperty;

import java.math.BigDecimal;
import java.util.List;

/**
 * Plaid-compatible flat transaction shape returned by sync endpoints.
 */
@JsonIgnoreProperties(ignoreUnknown = true)
public record SyncTransaction(
        @JsonProperty("transaction_id") String transactionId,
        @JsonProperty("account_id") String accountId,
        @JsonProperty("amount") BigDecimal amount,
        @JsonProperty("iso_currency_code") String isoCurrencyCode,
        @JsonProperty("unofficial_currency_code") String unofficialCurrencyCode,
        @JsonProperty("date") String date,
        @JsonProperty("datetime") String datetime,
        @JsonProperty("name") String name,
        @JsonProperty("merchant_name") String merchantName,
        @JsonProperty("pending") Boolean pending,
        @JsonProperty("category") List<String> category,
        @JsonProperty("running_balance_cents") Long runningBalanceCents,
        @JsonProperty("description_2") String description2,
        @JsonProperty("intercompany_transfer") IntercompanyTransfer intercompanyTransfer
) {
    /** Without {@code description2} and {@code intercompanyTransfer}. */
    public SyncTransaction(String transactionId, String accountId, BigDecimal amount, String isoCurrencyCode,
                           String unofficialCurrencyCode, String date, String datetime, String name,
                           String merchantName, Boolean pending, List<String> category, Long runningBalanceCents) {
        this(transactionId, accountId, amount, isoCurrencyCode, unofficialCurrencyCode, date, datetime, name,
                merchantName, pending, category, runningBalanceCents, null, null);
    }

    /** The transfer between two of the workspace's own accounts that the transaction is one side of. */
    @JsonIgnoreProperties(ignoreUnknown = true)
    public record IntercompanyTransfer(
            @JsonProperty("id") String id,
            @JsonProperty("status") String status,
            @JsonProperty("direction") String direction,
            @JsonProperty("counterpart_transaction_id") String counterpartTransactionId,
            @JsonProperty("counterpart_label") String counterpartLabel,
            @JsonProperty("counterpart_bank_name") String counterpartBankName
    ) {}
}
