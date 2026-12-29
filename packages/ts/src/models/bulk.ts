/**
 * BulkResult — POST /v2/transactions/bulk response shape.
 * Returns transactions for multiple accounts in a single round-trip. The optional fields are
 * always there in an answer; they are optional so that an object made for 0.2.0 still fits.
 */

import type { PageBasedPagination } from './account.js';
import type { CursorPagination, Transaction } from './transaction.js';

export interface BulkResult {
  account_id: string;
  /** Transactions on this page; `pagination.total_count` counts all of them. */
  total?: number;
  transactions: Transaction[];
  /**
   * Bulk pages by number: ask for `current_page + 1` while `has_more`. `has_more` is true when
   * the page is full, so the last one can be empty. `after_id` and `before_id` are always null.
   */
  pagination: CursorPagination & Partial<PageBasedPagination>;
}

export interface BulkResponse {
  bulk_results: BulkResult[];
  /** The same list, under the name the API gives it. */
  results?: BulkResult[];
}
