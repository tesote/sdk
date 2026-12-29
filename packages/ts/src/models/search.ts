/**
 * SearchResult — GET /v2/transactions/search response shape.
 */

import type { Transaction } from './transaction.js';

export interface SearchPagination {
  page: number;
  per_page: number;
  total_pages: number;
  total_count: number;
  /** True when the count stopped at the API's cap: there are at least `total_count` matches. */
  total_capped: boolean;
}

export interface SearchResult {
  transactions: Transaction[];
  pagination: SearchPagination;
  /** The same number as `pagination.total_count`. */
  total: number;
}
