import { describe, expect, it } from 'vitest';
import {
  ConfigError,
  InvalidStatusError,
  QueryTimeoutError,
  ServiceUnavailableError,
  SyncRateLimitExceededError,
  TesoteError,
  TimeoutError,
  TransportError,
  V2Client,
} from '../src/index.js';
import { InMemoryLRUCache, Transport } from '../src/transport.js';
import { callAt, getBody, getHeader, jsonResponse, makeFetchMock, rawResponse } from './helpers.js';

const FAST = { maxAttempts: 3, baseDelay: 1, maxDelay: 1 };

/** Headers arrive at once, the body never does; only the abort signal ends it. */
function stalledBody(init: RequestInit): Response {
  const body = new ReadableStream({
    start(controller) {
      controller.enqueue(new TextEncoder().encode('{"accounts":['));
      init.signal?.addEventListener('abort', () =>
        controller.error(new DOMException('This operation was aborted', 'AbortError')),
      );
    },
  });
  return new Response(body, { status: 200, headers: { 'content-type': 'application/json' } });
}

describe('Transport — timeouts', () => {
  it('covers the body, not only the headers', async () => {
    const fetch = (async (_url: unknown, init: RequestInit) =>
      stalledBody(init)) as unknown as typeof globalThis.fetch;
    const t = new Transport({
      apiKey: 'k',
      fetch,
      connectTimeout: 20,
      readTimeout: 20,
      retryPolicy: { maxAttempts: 1 },
    });
    const hung = new Promise((resolve) => setTimeout(() => resolve('still waiting'), 500));
    const outcome = await Promise.race([
      t.request({ method: 'GET', path: '/v2/accounts' }).catch((e: unknown) => e),
      hung,
    ]);
    expect(outcome).toBeInstanceOf(TimeoutError);
  });
});

describe('Transport — what is sent again', () => {
  it.each([502, 503, 504])('sends a POST once when %i comes back', async (status) => {
    const { fetch, calls } = makeFetchMock([jsonResponse(status, {}), jsonResponse(200, {})]);
    const t = new Transport({ apiKey: 'k', fetch, retryPolicy: FAST });
    await expect(
      t.request({ method: 'POST', path: '/v2/accounts/a1/sync', idempotencyKey: 'mine' }),
    ).rejects.toBeInstanceOf(TesoteError);
    expect(calls).toHaveLength(1);
  });

  it.each([
    ['HEAD', 2],
    ['PROPPATCH', 1],
    ['OPTIONS', 1],
  ])('sends %s %i time(s) when 503 comes back', async (method, times) => {
    const { fetch, calls } = makeFetchMock([jsonResponse(503, {}), jsonResponse(200, {})]);
    const t = new Transport({ apiKey: 'k', fetch, retryPolicy: FAST });
    const outcome = await t.request({ method, path: '/v2/accounts' }).catch((e: unknown) => e);
    expect(outcome instanceof ServiceUnavailableError).toBe(times === 1);
    expect(calls).toHaveLength(times);
  });

  it.each([0, -1, Number.NaN])('refuses a policy of %d attempts', (maxAttempts) => {
    const { fetch } = makeFetchMock([]);
    expect(() => new Transport({ apiKey: 'k', fetch, retryPolicy: { maxAttempts } })).toThrow(
      ConfigError,
    );
  });

  it('sends a sync that moves the position once, whatever its options say', async () => {
    const opts = { idempotencyKey: 'mine', retrySafe: true, params: { cursor: 'c1' } };
    for (const send of [
      (v2: V2Client) => v2.accounts.sync('a1', opts),
      (v2: V2Client) => v2.transactions.sync('a1', {}, opts),
      (v2: V2Client) => v2.transactions.sync('a1', { cursor: ' now ' }, opts),
      (v2: V2Client) => v2.transactions.syncLegacy({ account_id: 'a1' }, opts),
    ]) {
      const { fetch, calls } = makeFetchMock([jsonResponse(503, {}), jsonResponse(200, {})]);
      const v2 = new V2Client({ apiKey: 'k', fetch, retryPolicy: FAST });
      await expect(send(v2)).rejects.toBeInstanceOf(ServiceUnavailableError);
      expect(calls).toHaveLength(1);
      expect(getHeader(callAt(calls, 0), 'Idempotency-Key')).toBe('mine');
      expect(getBody(callAt(calls, 0))).not.toHaveProperty('cursor', 'c1');
    }
  });

  it('refuses a sync with other options', async () => {
    const { fetch, calls } = makeFetchMock([]);
    const { transactions } = new V2Client({ apiKey: 'k', fetch });
    const body = { cursor: 'c0', options: { cursor: 'now' } as object };
    await expect(transactions.sync('a1', body)).rejects.toBeInstanceOf(ConfigError);
    expect(calls).toHaveLength(0);
  });

  it('sends a POST marked retrySafe again after 503', async () => {
    const { fetch, calls } = makeFetchMock([jsonResponse(503, {}), jsonResponse(200, { ok: 1 })]);
    const t = new Transport({ apiKey: 'k', fetch, retryPolicy: FAST });
    await t.request({ method: 'POST', path: '/v2/transactions/bulk', retrySafe: true });
    expect(calls).toHaveLength(2);
  });

  it('sends a POST again after 429: the API refused it before doing anything', async () => {
    const { fetch, calls } = makeFetchMock([
      jsonResponse(429, { error_code: 'RATE_LIMIT_EXCEEDED', retry_after: 0 }),
      jsonResponse(200, { ok: 1 }),
    ]);
    const t = new Transport({ apiKey: 'k', fetch, retryPolicy: FAST });
    await t.request({ method: 'POST', path: '/v2/accounts/a1/sync' });
    expect(calls).toHaveLength(2);
  });

  it('does not repeat a query that timed out on the server', async () => {
    const { fetch, calls } = makeFetchMock([
      jsonResponse(503, { error_code: 'QUERY_TIMEOUT', error: 'narrow the range' }),
      jsonResponse(200, {}),
    ]);
    const t = new Transport({ apiKey: 'k', fetch, retryPolicy: FAST });
    const err = await t.request({ path: '/v2/transactions/search' }).catch((e: unknown) => e);
    expect(err).toBeInstanceOf(QueryTimeoutError);
    expect(err).toBeInstanceOf(ServiceUnavailableError);
    expect(calls).toHaveLength(1);
  });

  it('does not repeat a sync that is over its own limit', async () => {
    const { fetch, calls } = makeFetchMock([
      jsonResponse(429, { error_code: 'SYNC_RATE_LIMIT_EXCEEDED', retry_after: 3600 }),
      jsonResponse(202, {}),
    ]);
    const t = new Transport({ apiKey: 'k', fetch, retryPolicy: FAST });
    const err = await t
      .request({ method: 'POST', path: '/v2/accounts/a1/sync' })
      .catch((e: unknown) => e);
    expect(err).toBeInstanceOf(SyncRateLimitExceededError);
    expect((err as TesoteError).retryAfter).toBe(3600);
    expect(calls).toHaveLength(1);
  });
});

describe('Transport — cache', () => {
  it('is separate per API key and per base URL', async () => {
    const shared = new InMemoryLRUCache();
    const { fetch, calls } = makeFetchMock([
      jsonResponse(200, { owner: 'first' }),
      jsonResponse(200, { owner: 'second' }),
      jsonResponse(200, { owner: 'third' }),
    ]);
    const read = async (apiKey: string, baseUrl?: string) => {
      const t = new Transport({ apiKey, fetch, cacheBackend: shared, ...(baseUrl && { baseUrl }) });
      const res = await t.request<{ owner: string }>({ path: '/v2/accounts', cache: { ttl: 60 } });
      return res.data.owner;
    };
    expect(await read('sk_test_first_same-tail')).toBe('first');
    expect(await read('sk_test_second_same-tail')).toBe('second');
    expect(await read('sk_test_first_same-tail', 'https://api.example.test')).toBe('third');
    expect(await read('sk_test_first_same-tail')).toBe('first');
    expect(calls).toHaveLength(3);
  });

  it('never stores the API key itself', async () => {
    const keys: string[] = [];
    const backend = new InMemoryLRUCache();
    const set = backend.set.bind(backend);
    backend.set = (key, entry) => {
      keys.push(key);
      set(key, entry);
    };
    const { fetch } = makeFetchMock([jsonResponse(200, {})]);
    const t = new Transport({ apiKey: 'sk_test_abcd1234', fetch, cacheBackend: backend });
    await t.request({ path: '/v2/accounts', cache: { ttl: 60 } });
    expect(keys).toHaveLength(1);
    expect(keys[0]).not.toContain('abcd1234');
    expect(keys[0]).not.toContain('1234');
  });
});

describe('Transport — answers it cannot read', () => {
  it('raises on a success body that is not the JSON it says it is, and does not cache it', async () => {
    const json = { 'content-type': 'application/json' };
    const { fetch, calls } = makeFetchMock([
      rawResponse(200, '{"accounts":[', json),
      jsonResponse(200, { accounts: [] }),
    ]);
    const t = new Transport({ apiKey: 'k', fetch });
    const opts = { path: '/v2/accounts', cache: { ttl: 60 } };
    const err = await t.request(opts).catch((e: unknown) => e);
    expect(err).toBeInstanceOf(TransportError);
    expect((err as TesoteError).errorCode).toBe('INVALID_RESPONSE');
    expect((await t.request(opts)).data).toEqual({ accounts: [] });
    expect(calls).toHaveLength(2);
  });

  it('maps the newer error codes', async () => {
    const { fetch } = makeFetchMock([jsonResponse(400, { error_code: 'INVALID_STATUS' })]);
    const t = new Transport({ apiKey: 'k', fetch });
    await expect(t.request({ path: '/v2/accounts' })).rejects.toBeInstanceOf(InvalidStatusError);
  });
});

describe('Transport — Content-Type', () => {
  it.each(['POST', 'DELETE'])('is sent on a %s without a body', async (method) => {
    const { fetch, calls } = makeFetchMock([jsonResponse(200, {})]);
    const t = new Transport({ apiKey: 'k', fetch });
    await t.request({ method, path: '/v2/accounts/a1/sync' });
    expect(getHeader(callAt(calls, 0), 'content-type')).toBe('application/json');
  });
});
