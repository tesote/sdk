import { followCursor } from '../cursor.js';
import type { PageBasedPagination } from '../models/account.js';
import type { BulkResponse, BulkResult } from '../models/bulk.js';
import type { SearchPagination, SearchResult } from '../models/search.js';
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
 * `q`, an account or one of the filters is needed: a page, `start_date` and `end_date` alone are
 * none to the API, which answers with an InvalidQueryError. A search has no cursors and no
 * `scope`: those raise a ConfigError.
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
      { ids: [accountId], params, cacheTtl: 60 },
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
      { ids: [id], cacheTtl: 300 },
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
      { ids: [accountId], ...syncCall(body, opts) },
    );
    return res.data;
  }

  /**
   * POST /v2/transactions/sync, the older route: {@link sync} with the account in the body.
   * The account is required, as `account_id` or as `tesote_account_id`.
   */
  async syncLegacy(
    body: SyncRequestOptions & { account_id?: string; tesote_account_id?: string } = {},
    opts: { idempotencyKey?: string } = {},
  ): Promise<SyncResult> {
    const params = oneAccount(body);
    if (!params.tesote_account_id) throw invalidArgument('account_id is required');
    const res = await call<SyncResult>(
      this.transport,
      'POST /v2/transactions/sync',
      syncCall(params, opts),
    );
    return res.data;
  }

  /** POST /v2/transactions/bulk — one page of transactions for each of up to 100 accounts. */
  async bulk(body: BulkRequest, opts: { idempotencyKey?: string } = {}): Promise<BulkResponse> {
    const res = await call<{ results: (BulkResult & { pagination: PageBasedPagination })[] }>(
      this.transport,
      'POST /v2/transactions/bulk',
      // why: it only reads, POST carries the list of accounts.
      {
        params: toPage(body, BULK_MAX_PER_PAGE),
        retrySafe: true,
        idempotencyKey: opts.idempotencyKey,
      },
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
    const res = await call<{ transactions: Transaction[]; pagination: SearchPagination }>(
      this.transport,
      'GET /v2/transactions/search',
      { params: toPage(oneAccount(params), SEARCH_MAX_PER_PAGE) },
    );
    return { ...res.data, total: res.data.pagination.total_count };
  }
}

/** The account under the name the API reads, whichever of the two it was given by. */
function oneAccount<P extends { account_id?: string; tesote_account_id?: string }>(
  params: P,
): Omit<P, 'account_id'> {
  const { account_id, ...rest } = params;
  const account = rest.tesote_account_id ?? account_id;
  if ((account_id ?? account) !== account) {
    throw invalidArgument('tesote_account_id and account_id name two accounts');
  }
  return account === undefined ? rest : { ...rest, tesote_account_id: account };
}

/** Whether a sync may go out twice depends on its cursor alone, never on the caller's options. */
function syncCall(body: SyncRequestOptions, opts: { idempotencyKey?: string }): CallOptions {
  const { options, ...params } = body;
  for (const [name, value] of Object.entries(options ?? {})) {
    if (value === undefined) continue;
    throw invalidArgument(
      name === 'include_running_balance'
        ? `${name} is not a parameter: a setting of the workspace decides`
        : `options has no ${name}; give it beside options`,
    );
  }
  const cursor = params.cursor?.trim() ?? '';
  return {
    params,
    retrySafe: cursor !== '' && cursor !== 'now',
    idempotencyKey: opts.idempotencyKey,
  };
}
