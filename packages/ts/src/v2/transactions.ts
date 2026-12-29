import { followCursor } from '../cursor.js';
import type { BulkResponse, BulkResult } from '../models/bulk.js';
import type { SearchResult } from '../models/search.js';
import type { SyncResult } from '../models/sync_transaction.js';
import type { Transaction, TransactionListResponse } from '../models/transaction.js';
import { type CallOptions, call, invalidArgument, toPage } from '../operations.js';
import type { Transport } from '../transport.js';

const SEARCH_MAX_PER_PAGE = 250;
const BULK_MAX_PER_PAGE = 1000;

export interface V2TransactionListParams {
  start_date?: string;
  end_date?: string;
  scope?: string;
  page?: number;
  per_page?: number;
  transactions_after_id?: string;
  transactions_before_id?: string;
  transaction_date_after?: string;
  transaction_date_before?: string;
  created_after?: string;
  updated_after?: string;
  amount_min?: number;
  amount_max?: number;
  amount?: number;
  status?: string;
  category_id?: string;
  counterparty_id?: string;
  q?: string;
  type?: string;
  reference_code?: string;
  /** The bank's own reference for the movement; matches the whole value. */
  external_service_id?: string;
}

/**
 * The filters of the list. An export has no pages: `scope`, `page`, `per_page` and the
 * `transactions_*_id` cursors raise a ConfigError.
 */
export interface V2TransactionExportParams extends V2TransactionListParams {
  format?: 'csv' | 'json';
  /** Start a CSV with a byte order mark, for spreadsheet programs. */
  bom?: boolean;
}

export interface ExportResponse {
  /** The file as the API sent it: CSV or JSON, depending on `format`. */
  body: string;
  contentType: string | null;
  /** Suggested filename parsed from Content-Disposition (best-effort). */
  filename: string | null;
}

export interface SyncRequestOptions {
  count?: number;
  /**
   * The `next_cursor` of the page before. Without it, or with `now`, the API goes on from the
   * position it stored for this API key and moves it, so such a call is never sent twice.
   */
  cursor?: string | 'now' | null;
  options?: {
    /** @deprecated A setting of the workspace decides; giving it raises a ConfigError. */
    include_running_balance?: boolean;
  };
}

export interface BulkRequest {
  account_ids: string[];
  page?: number;
  /** Rows per account, up to 1000. */
  per_page?: number;
  start_date?: string;
  end_date?: string;
  /** Another name for `per_page`. */
  limit?: number;
  /** Rows to skip per account; a multiple of `limit`. Sent as `page`. */
  offset?: number;
}

/**
 * `q` or one of the filters is needed. A search has no cursors and no `scope`: those raise a
 * ConfigError.
 */
export interface SearchParams extends V2TransactionListParams {
  tesote_account_id?: string;
  /** Another name for `tesote_account_id`. */
  account_id?: string;
  /** Another name for `per_page`, up to 250. */
  limit?: number;
  /** Rows to skip; a multiple of `limit`. Sent as `page`. */
  offset?: number;
}

const DISPOSITION_FILENAME = /filename\*?=(?:UTF-8'')?"?([^";]+)"?/i;

function parseFilename(disposition: string | null): string | null {
  if (disposition === null) return null;
  const match = DISPOSITION_FILENAME.exec(disposition);
  if (match === null) return null;
  const raw = match[1];
  if (raw === undefined) return null;
  try {
    return decodeURIComponent(raw);
  } catch {
    return raw;
  }
}

export class V2TransactionsClient {
  constructor(private readonly transport: Transport) {}

  /** GET /v2/accounts/{id}/transactions */
  async listForAccount(
    accountId: string,
    params: V2TransactionListParams = {},
  ): Promise<TransactionListResponse> {
    const res = await call<TransactionListResponse>(
      this.transport,
      'GET /v2/accounts/{accountId}/transactions',
      { ids: [accountId], params, expects: 'transactions', cacheTtl: 60 },
    );
    return res.data;
  }

  /**
   * Async iterator over every page of /v2/accounts/{id}/transactions. With only
   * `transactions_before_id` it goes backwards from that transaction, newest first.
   */
  listAllForAccount(
    accountId: string,
    params: V2TransactionListParams = {},
  ): AsyncGenerator<Transaction, void, void> {
    return followCursor(params, (page) => this.listForAccount(accountId, page));
  }

  /** GET /v2/transactions/{id} */
  async get(id: string): Promise<Transaction> {
    const res = await call<{ transaction: Transaction }>(
      this.transport,
      'GET /v2/transactions/{transactionId}',
      { ids: [id], expects: 'transaction', cacheTtl: 300 },
    );
    return res.data.transaction;
  }

  /**
   * GET /v2/accounts/{id}/transactions/export — CSV or JSON file download.
   * The body is returned as a string; up to 10,000 transactions per call.
   */
  async export(accountId: string, params: V2TransactionExportParams = {}): Promise<ExportResponse> {
    const res = await call<string>(
      this.transport,
      'GET /v2/accounts/{accountId}/transactions/export',
      { ids: [accountId], params, responseType: 'text' },
    );
    return {
      body: res.data,
      contentType: res.headers.get('content-type'),
      filename: parseFilename(res.headers.get('content-disposition')),
    };
  }

  /**
   * POST /v2/accounts/{id}/transactions/sync — what was added, modified and removed since a
   * cursor.
   */
  async sync(
    accountId: string,
    body: SyncRequestOptions = {},
    opts: { idempotencyKey?: string } = {},
  ): Promise<SyncResult> {
    const res = await call<SyncResult>(
      this.transport,
      'POST /v2/accounts/{accountId}/transactions/sync',
      { ids: [accountId], ...syncCall(body), ...opts },
    );
    return res.data;
  }

  /**
   * POST /v2/transactions/sync, the older route: {@link sync} with the account in the body.
   * `account_id` is required.
   */
  async syncLegacy(
    body: SyncRequestOptions & { account_id?: string } = {},
    opts: { idempotencyKey?: string } = {},
  ): Promise<SyncResult> {
    const { account_id, ...rest } = body;
    if (account_id === undefined || account_id === '') {
      throw invalidArgument('account_id is required');
    }
    const res = await call<SyncResult>(this.transport, 'POST /v2/transactions/sync', {
      ...syncCall(rest, { tesote_account_id: account_id }),
      ...opts,
    });
    return res.data;
  }

  /** POST /v2/transactions/bulk — one page of transactions for each of up to 100 accounts. */
  async bulk(body: BulkRequest, opts: { idempotencyKey?: string } = {}): Promise<BulkResponse> {
    const res = await call<{ results: BulkResult[] }>(
      this.transport,
      'POST /v2/transactions/bulk',
      // why: it only reads, POST carries the list of accounts.
      { params: toPage(body, BULK_MAX_PER_PAGE), expects: 'results', retrySafe: true, ...opts },
    );
    const results = res.data.results.map((result) => ({
      ...result,
      pagination: {
        ...result.pagination,
        has_more: result.transactions.length >= result.pagination.per_page,
        after_id: null,
        before_id: null,
      },
    }));
    return { results, bulk_results: results };
  }

  /** GET /v2/transactions/search — across every account the API key can read. */
  async search(params: SearchParams): Promise<SearchResult> {
    const { account_id, ...rest } = params;
    if (account_id !== undefined && rest.tesote_account_id !== undefined) {
      throw invalidArgument('give tesote_account_id or account_id, not both');
    }
    const res = await call<Omit<SearchResult, 'total'>>(
      this.transport,
      'GET /v2/transactions/search',
      {
        params: {
          ...toPage(rest, SEARCH_MAX_PER_PAGE),
          tesote_account_id: rest.tesote_account_id ?? account_id,
        },
        expects: 'pagination',
      },
    );
    return { ...res.data, total: res.data.pagination.total_count };
  }
}

function syncCall(body: SyncRequestOptions, account: object = {}): CallOptions {
  const { options, ...rest } = body;
  if (options?.include_running_balance !== undefined) {
    throw invalidArgument(
      'include_running_balance is not a parameter: a setting of the workspace decides',
    );
  }
  const cursor = rest.cursor?.trim() ?? '';
  return {
    params: { ...account, ...rest },
    expects: 'added',
    retrySafe: cursor !== '' && cursor !== 'now',
  };
}
