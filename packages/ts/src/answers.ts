/**
 * The keys each JSON answer must have. Without one of them it is not the answer the SDK reads and
 * would look empty. How a key says what its value is, is written at `RequestOptions.requiredKeys`.
 * bin/check_parity.py compares them with the API description in spec/.
 */
import type { Operation } from './operations.js';

export const ANSWERS: { readonly [O in Operation]?: readonly string[] } = {
  'GET /status': ['status'],
  'GET /whoami': ['client{}'],
  'GET /v1/accounts': ['accounts[]', 'pagination.total_pages'],
  'GET /v1/accounts/{accountId}': ['account{}'],
  'GET /v1/accounts/{accountId}/transactions': ['transactions[]', 'pagination.has_more'],
  'GET /v1/transactions/{transactionId}': ['transaction{}'],
  'GET /v2/status': ['status'],
  'GET /v2/whoami': ['client{}'],
  'GET /v2/accounts': ['accounts[]', 'pagination.total_pages'],
  'GET /v2/accounts/{accountId}': ['account{}'],
  'POST /v2/accounts/{accountId}/sync': ['sync_session_id'],
  'GET /v2/accounts/{accountId}/transactions': ['transactions[]', 'pagination.has_more'],
  'POST /v2/accounts/{accountId}/transactions/sync': [
    'added[]',
    'modified[]',
    'removed[]',
    'has_more',
  ],
  'GET /v2/accounts/{accountId}/sync_sessions': ['sessions[]'],
  'GET /v2/accounts/{accountId}/sync_sessions/{sessionId}': ['id'],
  'POST /v2/transactions/sync': ['added[]', 'modified[]', 'removed[]', 'has_more'],
  'POST /v2/transactions/bulk': [
    'results[].account_id',
    'results[].transactions[]',
    'results[].pagination.per_page#',
  ],
  'GET /v2/transactions/search': ['transactions[]', 'pagination.total_count'],
  'GET /v2/transactions/{transactionId}': ['transaction{}'],
};
