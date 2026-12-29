import { createServer, type Server } from 'node:http';
import type { AddressInfo } from 'node:net';
import { afterEach, describe, expect, it, vi } from 'vitest';
import {
  NetworkError,
  RateLimitExceededError,
  type TesoteError,
  TransportError,
  V1Client,
  V2Client,
} from '../src/index.js';
import { InMemoryLRUCache, Transport } from '../src/transport.js';
import { callAt, getHeader, jsonResponse, makeFetchMock, rawResponse } from './helpers.js';

const JSON_TYPE = { 'content-type': 'application/json' };
const failure = (p: Promise<unknown>) => p.catch((e: unknown) => e) as Promise<TesoteError>;

const page = { pagination: { total_count: 0 } };
const sync = { added: [], modified: [], removed: [], next_cursor: null, has_more: false };
const entry = (account_id: string) => ({
  account_id,
  transactions: [],
  pagination: { per_page: 50 },
});

type Call = (v2: V2Client, v1: V1Client) => Promise<unknown>;
const READS: [string, Record<string, unknown>, Call][] = [
  ['v1 accounts', { accounts: [], ...page }, (_, v1) => v1.accounts.list()],
  ['v1 list', { transactions: [], ...page }, (_, v1) => v1.transactions.listForAccount('a1')],
  ['v2 accounts', { accounts: [], ...page }, (v2) => v2.accounts.list()],
  ['v2 list', { transactions: [], ...page }, (v2) => v2.transactions.listForAccount('a1')],
  ['search', { transactions: [], ...page }, (v2) => v2.transactions.search({ q: 'x' })],
  ['sync', sync, (v2) => v2.transactions.sync('a1', { cursor: 'c0' })],
  ['older sync', sync, (v2) => v2.transactions.syncLegacy({ account_id: 'a1' })],
];

function clients(...responses: Response[]) {
  const { fetch, calls } = makeFetchMock(responses);
  const opts = { apiKey: 'k', fetch };
  return { v1: new V1Client(opts), v2: new V2Client(opts), calls };
}

describe('half an answer', () => {
  it.each(READS)('is an error: %s', async (_name, whole, call) => {
    const { v1, v2 } = clients(jsonResponse(200, whole));
    await call(v2, v1);
    for (const key of Object.keys(whole).filter((name) => name !== 'next_cursor')) {
      for (const half of [
        { ...whole, [key]: undefined },
        { ...whole, [key]: null },
      ]) {
        const { v1, v2 } = clients(jsonResponse(200, half));
        const err = await failure(call(v2, v1));
        expect(err, key).toBeInstanceOf(TransportError);
        expect(err.errorCode).toBe('INVALID_RESPONSE');
        expect(err.message).toContain(key);
      }
    }
  });

  it.each(['account_id', 'transactions', 'pagination'])(
    'is an error: bulk with an account without %s',
    async (key) => {
      const { v2 } = clients(
        jsonResponse(200, { results: [entry('a0'), { ...entry('a1'), [key]: undefined }] }),
        jsonResponse(200, { results: [entry('a0'), { ...entry('a1'), pagination: {} }] }),
      );
      for (const part of [key, 'per_page']) {
        const err = await failure(v2.transactions.bulk({ account_ids: ['a0', 'a1'] }));
        expect(err, part).toBeInstanceOf(TransportError);
        expect(err.errorCode).toBe('INVALID_RESPONSE');
        expect(err.message).toContain(key === 'pagination' ? 'pagination' : part);
      }
    },
  );

  it('is not cached', async () => {
    const { v2, calls } = clients(
      jsonResponse(200, {}),
      jsonResponse(200, { accounts: [{ id: 'a1' }], ...page }),
    );
    expect(await failure(v2.accounts.list())).toBeInstanceOf(TransportError);
    expect((await v2.accounts.list()).accounts).toHaveLength(1);
    expect((await v2.accounts.list()).accounts).toHaveLength(1);
    expect(calls).toHaveLength(2);
  });
});

describe('a cached entry that is no whole answer', () => {
  it('is not used', async () => {
    const { fetch, calls } = makeFetchMock([
      jsonResponse(200, {}),
      jsonResponse(200, { accounts: [], ...page }),
    ]);
    const cacheBackend = new InMemoryLRUCache();
    const opts = { apiKey: 'k', fetch, cacheBackend };
    await new Transport(opts).request({ path: '/v2/accounts', cache: { ttl: 60 } });
    expect((await new V2Client(opts).accounts.list()).accounts).toEqual([]);
    expect(calls).toHaveLength(2);
  });
});

describe('transactions.search', () => {
  it.each([{ account_id: 'a1' }, { tesote_account_id: 'a1' }, { status: 'posted' }])(
    'takes %o alone',
    async (params) => {
      const { v2, calls } = clients(jsonResponse(200, { transactions: [], ...page }));
      await v2.transactions.search(params);
      expect(calls).toHaveLength(1);
    },
  );
});

describe('the cache', () => {
  it('is separate per credential, and a call cannot replace the one of the client', async () => {
    const shared = new InMemoryLRUCache();
    const { fetch, calls } = makeFetchMock([
      jsonResponse(200, { owner: 'first' }),
      jsonResponse(200, { owner: 'second' }),
    ]);
    const read = async (apiKey: string, headers: Record<string, string>) => {
      const t = new Transport({ apiKey, fetch, cacheBackend: shared });
      const opts = { path: '/v2/accounts', cache: { ttl: 60 }, headers };
      return (await t.request<{ owner: string }>(opts)).data.owner;
    };
    expect(await read('sk_first', { authorization: 'Bearer sk_second' })).toBe('first');
    expect(getHeader(callAt(calls, 0), 'authorization')).toBe('Bearer sk_first');
    expect(await read('sk_second', {})).toBe('second');
    expect(await read('sk_first', {})).toBe('first');
    expect(calls).toHaveLength(2);
  });

  it('is cleared by a mutation whose answer cannot be read', async () => {
    const { fetch, calls } = makeFetchMock([
      jsonResponse(200, { n: 1 }),
      rawResponse(200, '{"message":', JSON_TYPE),
      jsonResponse(200, { n: 2 }),
    ]);
    const t = new Transport({ apiKey: 'k', fetch });
    const read = { path: '/v2/accounts/a1', cache: { ttl: 60 } };
    await t.request(read);
    const mutation = t.request({ method: 'POST', path: '/v2/accounts/a1/sync' });
    expect(await failure(mutation)).toBeInstanceOf(TransportError);
    expect((await t.request(read)).data).toEqual({ n: 2 });
    expect(calls).toHaveLength(3);
  });
});

describe('Retry-After', () => {
  afterEach(() => {
    vi.useRealTimers();
  });

  const limited = (seconds: string) => rawResponse(429, '{}', { 'Retry-After': seconds });

  it.each(['61', '3600', '99999999999999999999'])(
    'of %s s is over the limit: the error comes at once',
    async (seconds) => {
      vi.useFakeTimers();
      const { fetch, calls } = makeFetchMock([limited(seconds), jsonResponse(200, {})]);
      const t = new Transport({ apiKey: 'k', fetch });
      const outcome = failure(t.request({ path: '/v2/accounts' }));
      await vi.advanceTimersByTimeAsync(10_000);
      expect(calls).toHaveLength(1);
      expect(await outcome).toBeInstanceOf(RateLimitExceededError);
      expect((await outcome).retryAfter).toBe(Number(seconds));
    },
  );

  it('of up to a minute is waited for in full', async () => {
    vi.useFakeTimers();
    const { fetch, calls } = makeFetchMock([limited('60'), jsonResponse(200, { ok: 1 })]);
    const t = new Transport({ apiKey: 'k', fetch });
    const outcome = t.request({ path: '/v2/accounts' });
    await vi.advanceTimersByTimeAsync(59_000);
    expect(calls).toHaveLength(1);
    await vi.advanceTimersByTimeAsync(1_000);
    expect((await outcome).data).toEqual({ ok: 1 });
  });
});

describe('a kept-alive connection that drops', () => {
  let server: Server | undefined;
  afterEach(() => {
    server?.close();
  });

  it('gets a mutation once', async () => {
    let posts = 0;
    const own = createServer((req, res) => {
      req.resume().on('end', () => {
        if (req.method === 'POST') {
          posts += 1;
          req.socket.destroy();
          return;
        }
        res.setHeader('content-type', 'application/json');
        res.end('{}');
      });
    });
    server = own;
    await new Promise<void>((resolve) => own.listen(0, '127.0.0.1', resolve));
    const { port } = own.address() as AddressInfo;
    const t = new Transport({ apiKey: 'k', baseUrl: `http://127.0.0.1:${port}` });
    await t.request({ path: '/status' });
    const err = await failure(
      t.request({ method: 'POST', path: '/v2/accounts/a1/sync', body: {} }),
    );
    expect(err).toBeInstanceOf(NetworkError);
    expect(posts).toBe(1);
  });
});
