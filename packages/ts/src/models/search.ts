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
  /** The same number as `pagination.total_count`. */
  total: number;
  /** Always there in an answer; optional so that an object made for 0.2.0 still fits. */
  pagination?: SearchPagination;
}
