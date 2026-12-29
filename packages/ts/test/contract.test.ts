import { describe, expect, it } from 'vitest';
import {
  ConfigError,
  ServiceUnavailableError,
  type TesoteError,
  TransportError,
  V1Client,
  V2Client,
} from '../src/index.js';
import {
  callAt,
  type FetchCall,
  getBody,
  jsonResponse,
  makeFetchMock,
  rawResponse,
} from './helpers.js';

/** Request and answer shapes of the API, as spec/v1.openapi.yaml and spec/v2.openapi.yaml give them. */

const FAST = { maxAttempts: 3, baseDelay: 1, maxDelay: 1 };

const transaction = (id: string) => ({
  id,
  status: 'posted',
  data: {
    amount_cents: 1000,
    currency: 'VES',
    description: 'coffee',
    description_2: 'branch 7',
    transaction_date: '2026-04-28',
    created_at: null,
    created_at_date: null,
    note: null,
    external_service_id: null,
  },
  tesote_imported_at: '2026-04-28T12:00:00Z',
  tesote_updated_at: '2026-04-28T12:00:00Z',
  transaction_categories: [],
  counterparty: { name: 'Acme', external_identifier: 'c-1', email: null },
});

const emptySync = {
  added: [],
  modified: [],
  removed: [],
  next_cursor: null,
  has_more: false,
  cursor_used: null,
  cursor_resolved_from: 'stored',
};

const query = (call: FetchCall) => Object.fromEntries(new URL(call.url).searchParams);

function v2(...responses: Response[]) {
  const { fetch, calls } = makeFetchMock(responses);
  return { client: new V2Client({ apiKey: 'k', fetch, retryPolicy: FAST }), calls };
}

const failure = (p: Promise<unknown>) => p.catch((e: unknown) => e) as Promise<TesoteError>;

describe('transactions.search', () => {
  const answer = (ids: string[] = []) =>
    jsonResponse(200, {
      transactions: ids.map(transaction),
      pagination: { page: 3, per_page: 25, total_pages: 9, total_count: 10000, total_capped: true },
    });

  it('sends the names the API reads for account_id, limit and offset', async () => {
    const { client, calls } = v2(answer());
    await client.transactions.search({ q: 'coffee', account_id: 'a1', limit: 25, offset: 50 });
    expect(query(callAt(calls, 0))).toEqual({
      q: 'coffee',
      tesote_account_id: 'a1',
      per_page: '25',
      page: '3',
    });
  });

  it('takes the API names as they are, and needs no q when another filter is there', async () => {
    const { client, calls } = v2(answer());
    await client.transactions.search({
      external_service_id: 'REF-001',
      tesote_account_id: 'a1',
      page: 2,
      per_page: 10,
    });
    expect(query(callAt(calls, 0))).toEqual({
      external_service_id: 'REF-001',
      tesote_account_id: 'a1',
      page: '2',
      per_page: '10',
    });
  });

  it('returns the pagination and the capped total', async () => {
    const { client } = v2(answer(['t1']));
    const r = await client.transactions.search({ q: 'coffee' });
    expect(r.total).toBe(10000);
    expect(r.pagination?.total_pages).toBe(9);
    expect(r.pagination?.total_capped).toBe(true);
    expect(r.transactions[0]?.data.description_2).toBe('branch 7');
    expect(r.transactions[0]?.counterparty?.external_identifier).toBe('c-1');
  });

  it.each([
    ['an offset that is not a page start', { limit: 20, offset: 30 }],
    ['a page larger than the API gives', { limit: 251 }],
    ['a limit of zero', { limit: 0 }],
    ['both pairs', { limit: 20, page: 2 }],
    ['two accounts under two names', { account_id: 'a1', tesote_account_id: 'a2' }],
    ['a cursor', { transactions_after_id: 't1' }],
    ['a scope', { scope: 'all' }],
  ])('raises before sending %s', async (_name, params) => {
    const { client, calls } = v2();
    const err = await failure(client.transactions.search({ q: 'x', ...params }));
    expect(err).toBeInstanceOf(ConfigError);
    expect(err.errorCode).toBe('INVALID_ARGUMENT');
    expect(calls).toHaveLength(0);
  });
});

describe('transactions.bulk', () => {
  const answer = (rows: string[], perPage: number) =>
    jsonResponse(200, {
      results: [
        {
          account_id: 'a1',
          total: rows.length,
          transactions: rows.map(transaction),
          pagination: { current_page: 1, per_page: perPage, total_pages: 6, total_count: 12 },
        },
      ],
    });

  it('reads results', async () => {
    const { client } = v2(answer(['t1', 't2'], 2));
    const r = await client.transactions.bulk({ account_ids: ['a1'], per_page: 2 });
    for (const results of [r.results, r.bulk_results]) {
      expect(results?.[0]?.transactions.map((t) => t.id)).toEqual(['t1', 't2']);
      expect(results?.[0]?.total).toBe(2);
      expect(results?.[0]?.pagination).toMatchObject({
        has_more: true,
        per_page: 2,
        total_pages: 6,
      });
    }
  });

  it('says there is no more when the page is not full', async () => {
    const { client } = v2(answer(['t1'], 2));
    const r = await client.transactions.bulk({ account_ids: ['a1'] });
    expect(r.results?.[0]?.pagination.has_more).toBe(false);
  });

  it('sends limit and offset as a page', async () => {
    const { client, calls } = v2(answer([], 10));
    await client.transactions.bulk({
      account_ids: ['a1'],
      limit: 10,
      offset: 10,
      start_date: '2026-01-01',
    });
    expect(getBody(callAt(calls, 0))).toEqual({
      account_ids: ['a1'],
      page: 2,
      per_page: 10,
      start_date: '2026-01-01',
    });
  });

  it('only reads, so it is sent again after 503', async () => {
    const { client, calls } = v2(jsonResponse(503, {}), answer([], 10));
    await client.transactions.bulk({ account_ids: ['a1'] });
    expect(calls).toHaveLength(2);
  });

  it('raises when the answer has no results', async () => {
    const { client } = v2(jsonResponse(200, { something: [] }));
    const err = await failure(client.transactions.bulk({ account_ids: ['a1'] }));
    expect(err).toBeInstanceOf(TransportError);
    expect(err.errorCode).toBe('INVALID_RESPONSE');
  });
});

describe('transactions.sync', () => {
  it.each([undefined, null, '', 'now'])('is sent once with cursor %j', async (cursor) => {
    const { client, calls } = v2(jsonResponse(503, {}), jsonResponse(200, emptySync));
    const err = await failure(client.transactions.sync('a1', { cursor }));
    expect(err).toBeInstanceOf(ServiceUnavailableError);
    expect(calls).toHaveLength(1);
  });

  it('is sent again with a cursor of its own', async () => {
    const { client, calls } = v2(jsonResponse(503, {}), jsonResponse(200, emptySync));
    const r = await client.transactions.sync('a1', { cursor: 'c1' });
    expect(calls).toHaveLength(2);
    expect(r.cursor_resolved_from).toBe('stored');
  });

  it('legacy: sends the account as tesote_account_id', async () => {
    const { client, calls } = v2(jsonResponse(200, emptySync));
    await client.transactions.syncLegacy({ account_id: 'a1', count: 10 });
    expect(getBody(callAt(calls, 0))).toEqual({ tesote_account_id: 'a1', count: 10 });
  });

  it('legacy: raises without an account', async () => {
    const { client, calls } = v2();
    const err = await failure(client.transactions.syncLegacy({ count: 10 }));
    expect(err).toBeInstanceOf(ConfigError);
    expect(calls).toHaveLength(0);
  });

  it('raises on include_running_balance, which the workspace decides', async () => {
    const { client, calls } = v2();
    const err = await failure(
      client.transactions.sync('a1', { options: { include_running_balance: true } }),
    );
    expect(err).toBeInstanceOf(ConfigError);
    expect(calls).toHaveLength(0);
  });
});

describe('transactions.export', () => {
  it('returns the JSON body exactly as sent', async () => {
    const text = '[\n  {"id": "t1", "amount": 10.50}\n]';
    const { client } = v2(rawResponse(200, text, { 'content-type': 'application/json' }));
    expect((await client.transactions.export('a1', { format: 'json' })).body).toBe(text);
  });

  it.each([{ page: 2 }, { per_page: 10 }, { transactions_after_id: 't1' }, { scope: 'all' }])(
    'raises on %o, which the API would ignore',
    async (params) => {
      const { client, calls } = v2();
      const err = await failure(client.transactions.export('a1', params));
      expect(err).toBeInstanceOf(ConfigError);
      expect(calls).toHaveLength(0);
    },
  );
});

describe('single records', () => {
  const account = { id: 'a1', name: 'Main' };

  it('are read from their envelope', async () => {
    const { fetch } = makeFetchMock([
      jsonResponse(200, { account }),
      jsonResponse(200, { transaction: transaction('t1') }),
    ]);
    const v1 = new V1Client({ apiKey: 'k', fetch });
    expect((await v1.accounts.get('a1')).name).toBe('Main');
    expect((await v1.transactions.get('t1')).id).toBe('t1');

    const { client } = v2(
      jsonResponse(200, { account }),
      jsonResponse(200, { transaction: transaction('t1') }),
    );
    expect((await client.accounts.get('a1')).name).toBe('Main');
    expect((await client.transactions.get('t1')).id).toBe('t1');
  });

  it('raise when the envelope is not there', async () => {
    const { client } = v2(jsonResponse(200, account), jsonResponse(200, transaction('t1')));
    expect((await failure(client.accounts.get('a1'))).errorCode).toBe('INVALID_RESPONSE');
    expect((await failure(client.transactions.get('t1'))).errorCode).toBe('INVALID_RESPONSE');
  });
});

describe('lists', () => {
  it('page backwards when only transactions_before_id is given', async () => {
    const page = (ids: string[], more: boolean) =>
      jsonResponse(200, {
        total: 3,
        total_capped: false,
        transactions: ids.map(transaction),
        pagination: {
          has_more: more,
          per_page: 2,
          after_id: ids[0],
          before_id: ids[ids.length - 1],
        },
      });
    const { client, calls } = v2(page(['t4', 't3'], true), page(['t2'], false));
    const ids: string[] = [];
    for await (const t of client.transactions.listAllForAccount('a1', {
      transactions_before_id: 't5',
    }))
      ids.push(t.id);
    expect(ids).toEqual(['t4', 't3', 't2']);
    expect(query(callAt(calls, 1))).toEqual({ transactions_before_id: 't3' });
  });

  it('raise on a parameter the API does not have', async () => {
    const { client, calls } = v2();
    const params = { transaction_date_from: '2026-01-01' } as object;
    const err = await failure(client.transactions.listForAccount('a1', params));
    expect(err).toBeInstanceOf(ConfigError);
    expect(err.message).toContain('transaction_date_from');
    expect(calls).toHaveLength(0);
  });
});

describe('syncSessions', () => {
  const session = (id: string) => ({ id, status: 'completed', started_at: '2026-04-28T12:00:00Z' });
  const answer = (ids: string[]) =>
    jsonResponse(200, { total: ids.length, sessions: ids.map(session) });

  it('list reads sessions and fills the page from the request', async () => {
    const { client } = v2(answer(['s1', 's2']));
    const r = await client.syncSessions.list('a1', { limit: 2, offset: 4 });
    expect(r.sync_sessions.map((s) => s.id)).toEqual(['s1', 's2']);
    expect(r.sync_sessions).toEqual(r.sessions);
    expect(r).toMatchObject({ total: 2, limit: 2, offset: 4, has_more: true });
  });

  it('listAll goes on until a page is not full', async () => {
    const { client, calls } = v2(answer(['s1', 's2']), answer(['s3', 's4']), answer(['s5']));
    const ids: string[] = [];
    for await (const s of client.syncSessions.listAll('a1', { limit: 2 })) ids.push(s.id);
    expect(ids).toEqual(['s1', 's2', 's3', 's4', 's5']);
    expect(calls.map((c) => query(c).offset)).toEqual(['0', '2', '4']);
  });

  it('listAll knows the API gives at most 100 a page', async () => {
    const hundred = Array.from({ length: 100 }, (_, i) => `s${i}`);
    const { client, calls } = v2(answer(hundred), answer(['last']));
    const ids: string[] = [];
    for await (const s of client.syncSessions.listAll('a1', { limit: 500 })) ids.push(s.id);
    expect(ids).toHaveLength(101);
    expect(query(callAt(calls, 1)).offset).toBe('100');
  });
});

describe('endpoints the API no longer has', () => {
  it('raise EndpointRemovedError without a request', async () => {
    const { client, calls } = v2();
    const order = { amount: '1', currency: 'VES', description: 'x' };
    const all: Promise<unknown>[] = [
      client.transactionOrders.list('a1'),
      client.transactionOrders.listAll('a1').next(),
      client.transactionOrders.get('a1', 'o1'),
      client.transactionOrders.create('a1', order),
      client.transactionOrders.submit('a1', 'o1'),
      client.transactionOrders.cancel('a1', 'o1'),
      client.batches.create('a1', { orders: [order] }),
      client.batches.get('a1', 'b1'),
      client.batches.approve('a1', 'b1'),
      client.batches.submit('a1', 'b1'),
      client.batches.cancel('a1', 'b1'),
      client.paymentMethods.list(),
      client.paymentMethods.listAll().next(),
      client.paymentMethods.get('p1'),
      client.paymentMethods.create({ method_type: 'wire', currency: 'USD', details: {} }),
      client.paymentMethods.update('p1', {}),
      client.paymentMethods.delete('p1'),
    ];
    for (const p of all) {
      const err = await failure(p);
      expect(err.name).toBe('EndpointRemovedError');
      expect(err.errorCode).toBe('ENDPOINT_REMOVED');
    }
    expect(calls).toHaveLength(0);
  });
});
