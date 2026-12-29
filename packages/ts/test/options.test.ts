import { describe, expect, it } from 'vitest';
import { V1Client, V2Client } from '../src/index.js';
import { OPERATIONS } from '../src/operations.js';
import type { AccountListParams } from '../src/v1/accounts.js';
import type { TransactionListParams } from '../src/v1/transactions.js';
import type { SyncSessionListParams } from '../src/v2/sync_sessions.js';
import type {
  BulkRequest,
  SearchParams,
  SyncRequestOptions,
  V2TransactionExportParams,
  V2TransactionListParams,
} from '../src/v2/transactions.js';
import { callAt, getBody, getHeader, jsonResponse, makeFetchMock } from './helpers.js';

/** Every option of every method, each with its own name as the value; `Required` keeps it whole. */

const accounts: Required<AccountListParams> = {
  page: 2,
  per_page: 3,
  include: 'include',
  sort: 'sort',
};

const v1List: Required<TransactionListParams> = {
  start_date: 'start_date',
  end_date: 'end_date',
  scope: 'scope',
  page: 2,
  per_page: 3,
  transactions_after_id: 'transactions_after_id',
  transactions_before_id: 'transactions_before_id',
};

const v2List: Required<V2TransactionListParams> = {
  ...v1List,
  transaction_date_after: 'transaction_date_after',
  transaction_date_before: 'transaction_date_before',
  created_after: 'created_after',
  updated_after: 'updated_after',
  amount_min: 1,
  amount_max: 2,
  amount: 3,
  status: 'status',
  category_id: 'category_id',
  counterparty_id: 'counterparty_id',
  q: 'q',
  type: 'type',
  reference_code: 'reference_code',
  external_service_id: 'external_service_id',
};

type Paging = 'scope' | 'page' | 'per_page' | 'transactions_after_id' | 'transactions_before_id';
const { scope, page, per_page, transactions_after_id, transactions_before_id, ...filters } = v2List;

const exported: Required<Omit<V2TransactionExportParams, Paging>> = {
  ...filters,
  format: 'csv',
  bom: true,
};

// why: account_id, limit and offset are second names, and scope and cursors are refused here
const search: Required<
  Omit<SearchParams, Exclude<Paging, 'page' | 'per_page'> | 'account_id' | 'limit' | 'offset'>
> = { ...filters, page, per_page, tesote_account_id: 'tesote_account_id' };

const bulk: Required<Omit<BulkRequest, 'limit' | 'offset'>> = {
  account_ids: ['a1'],
  page: 2,
  per_page: 3,
  start_date: 'start_date',
  end_date: 'end_date',
};

const sync: Required<Omit<SyncRequestOptions, 'options'>> = { count: 5, cursor: 'cursor' };

const sessions: Required<SyncSessionListParams> = { limit: 2, offset: 4, status: 'completed' };

const opts = { idempotencyKey: 'mine' };

const CALLS: Record<string, (v1: V1Client, v2: V2Client) => Promise<unknown>> = {
  'GET /v1/accounts': (v1) => v1.accounts.list(accounts),
  'GET /v1/accounts/{accountId}/transactions': (v1) => v1.transactions.listForAccount('a', v1List),
  'GET /v2/accounts': (_, v2) => v2.accounts.list(accounts),
  'POST /v2/accounts/{accountId}/sync': (_, v2) => v2.accounts.sync('a', opts),
  'GET /v2/accounts/{accountId}/transactions': (_, v2) =>
    v2.transactions.listForAccount('a', v2List),
  'GET /v2/accounts/{accountId}/transactions/export': (_, v2) =>
    v2.transactions.export('a', exported),
  'POST /v2/accounts/{accountId}/transactions/sync': (_, v2) =>
    v2.transactions.sync('a', sync, opts),
  'GET /v2/accounts/{accountId}/sync_sessions': (_, v2) => v2.syncSessions.list('a', sessions),
  'POST /v2/transactions/sync': (_, v2) =>
    v2.transactions.syncLegacy({ ...sync, account_id: 'tesote_account_id' }, opts),
  'POST /v2/transactions/bulk': (_, v2) => v2.transactions.bulk(bulk, opts),
  'GET /v2/transactions/search': (_, v2) => v2.transactions.search(search),
};

const ANY_ANSWER = {
  accounts: [],
  transactions: [],
  pagination: { has_more: false, total_count: 0, total_pages: 0 },
  sessions: [],
  results: [],
  sync_session_id: 's1',
  added: [],
  modified: [],
  removed: [],
  has_more: false,
};

describe('every option', () => {
  it.each(Object.entries(OPERATIONS).filter(([name, names]) => names.length > 0 || name in CALLS))(
    'is sent under its name: %s',
    async (operation, names) => {
      const { fetch, calls } = makeFetchMock([jsonResponse(200, ANY_ANSWER)]);
      const client = { apiKey: 'k', fetch };
      const send = CALLS[operation];
      expect(send, 'has parameters and no call in this test').toBeDefined();
      await send?.(new V1Client(client), new V2Client(client));

      const call = callAt(calls, 0);
      const wire = operation.startsWith('GET ')
        ? Object.fromEntries(new URL(call.url).searchParams)
        : (getBody(call) as Record<string, unknown>);
      expect(Object.keys(wire).sort()).toEqual([...names].sort());
      for (const [name, value] of Object.entries(wire)) {
        if (typeof value === 'string' && value in OPTION_NAMES) expect(value).toBe(name);
      }
      if (!operation.startsWith('GET '))
        expect(getHeader(call, 'idempotency-key')).toBe(opts.idempotencyKey);
    },
  );
});

const OPTION_NAMES = Object.fromEntries(
  Object.values(OPERATIONS)
    .flat()
    .map((name) => [name, true]),
);
