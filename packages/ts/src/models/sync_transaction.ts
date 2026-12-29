/**
 * SyncTransaction — v2 sync response shape (Plaid-compatible flattened model).
 * Returned in `added` / `modified` arrays by POST /v2/accounts/{id}/transactions/sync.
 * The API leaves out a key that has no value.
 */

/** The intercompany transfer a movement is one side of. */
export interface SyncTransactionIntercompanyTransfer {
  id: string;
  status: string;
  direction: string;
  counterpart_transaction_id?: string;
  counterpart_label?: string;
  counterpart_bank_name?: string;
}

export interface SyncTransaction {
  transaction_id: string;
  account_id: string;
  amount: number;
  iso_currency_code: string;
  unofficial_currency_code: string;
  date: string;
  datetime: string | null;
  name: string;
  /** A second description, from the banks that give one. */
  description_2?: string;
  merchant_name: string | null;
  pending: boolean;
  category: string[];
  /** Conditional: only when running balances are enabled. */
  running_balance_cents?: number;
  intercompany_transfer?: SyncTransactionIntercompanyTransfer;
}

export interface SyncRemoved {
  transaction_id: string;
  account_id: string;
}

export interface SyncResult {
  added: SyncTransaction[];
  modified: SyncTransaction[];
  removed: SyncRemoved[];
  next_cursor: string | null;
  has_more: boolean;
  /** The position this page was read from. */
  cursor_used?: string | null;
  /** How the API found that position: `explicit`, `stored`, `window_anchor` or `beginning`. */
  cursor_resolved_from?: string;
}
