import { describe, expect, it } from 'vitest';
import {
  ApiError,
  type BulkResponse,
  type BulkResult,
  ConfigError,
  type SearchResult,
  type SyncResult,
  type SyncSession,
  type Transaction,
  V2Client,
} from '../src/index.js';
import type { SyncSessionListResponse, SyncStartResponse } from '../src/models/sync_session.js';
import { Transport } from '../src/transport.js';
import { callAt, getBody, jsonResponse, makeFetchMock } from './helpers.js';

/** Objects of the shape that version 0.2.0 declares. That they compile is the test. */

const transaction: Transaction = {
  id: 't1',
  status: 'posted',
  data: {
    amount_cents: 1,
    currency: 'USD',
    description: 'd',
    transaction_date: '2026-01-01',
    created_at: null,
    created_at_date: null,
    note: null,
    external_service_id: null,
  },
  tesote_imported_at: '2026-01-01T00:00:00Z',
  tesote_updated_at: '2026-01-01T00:00:00Z',
  transaction_categories: [],
  counterparty: { name: 'n' },
};
const account: BulkResult = {
  account_id: 'a1',
  transactions: [transaction],
  pagination: { has_more: false, per_page: 50, after_id: null, before_id: null },
};
const bulk: BulkResponse = { bulk_results: [account] };
const search: SearchResult = { transactions: [transaction], total: 1 };
const sync: SyncResult = {
  added: [],
  modified: [],
  removed: [],
  next_cursor: null,
  has_more: false,
};
const session: SyncSession = {
  id: 's1',
  status: 'completed',
  started_at: '2026-01-01T00:00:00Z',
  completed_at: null,
  transactions_synced: 1,
  accounts_count: 1,
  error: null,
  performance: { total_duration: 1, complexity_score: 1, sync_speed_score: 1 },
};
const started: SyncStartResponse = {
  message: 'm',
  sync_session_id: 's1',
  status: 'pending',
  started_at: '2026-01-01T00:00:00Z',
};
const sessions: SyncSessionListResponse = {
  sync_sessions: [session],
  limit: 50,
  offset: 0,
  has_more: false,
};

describe('the types', () => {
  it('fit a stand-in written for 0.2.0', async () => {
    const client = new V2Client({ apiKey: 'k', fetch: makeFetchMock([]).fetch });
    client.transactions.bulk = async () => bulk;
    client.transactions.search = async () => search;
    client.transactions.sync = async () => sync;
    client.accounts.sync = async () => started;
    client.syncSessions.list = async () => sessions;
    const found = [];
    for await (const { id } of client.syncSessions.listAll('a1')) found.push(id);
    expect(found).toEqual(['s1']);
  });
});

describe('syncLegacy', () => {
  it.each([
    { account_id: 'a1' },
    { tesote_account_id: 'a1' },
    { account_id: 'a1', tesote_account_id: 'a1' },
  ])('takes %o', async (account) => {
    const { fetch, calls } = makeFetchMock([jsonResponse(200, sync)]);
    await new V2Client({ apiKey: 'k', fetch }).transactions.syncLegacy({ ...account, count: 5 });
    expect(getBody(callAt(calls, 0))).toEqual({ tesote_account_id: 'a1', count: 5 });
  });

  it('refuses two different accounts, and none', async () => {
    const { fetch, calls } = makeFetchMock([]);
    const { transactions } = new V2Client({ apiKey: 'k', fetch });
    for (const body of [{ account_id: 'a1', tesote_account_id: 'a2' }, {}]) {
      await expect(transactions.syncLegacy(body)).rejects.toBeInstanceOf(ConfigError);
    }
    expect(calls).toHaveLength(0);
  });
});

describe('a refused scope', () => {
  it.each(['FORBIDDEN_ACCOUNT_SCOPE', 'FORBIDDEN_ACTION_SCOPE'])(
    'is an ApiError: %s',
    async (c) => {
      const { fetch } = makeFetchMock([jsonResponse(403, { error_code: c })]);
      const request = new Transport({ apiKey: 'k', fetch }).request({ path: '/v2/accounts' });
      await expect(request).rejects.toBeInstanceOf(ApiError);
    },
  );
});
