import { describe, expect, it } from 'vitest';
import { ConfigError, TransportError, V1Client, V2Client } from '../src/index.js';
import { jsonResponse, makeFetchMock } from './helpers.js';

/** Every iterator ends, or raises, and never asks for the same page twice. */

function clients(...pages: unknown[]) {
  const { fetch, calls } = makeFetchMock(pages.map((page) => jsonResponse(200, page)));
  const opts = { apiKey: 'k', fetch };
  return { v1: new V1Client(opts), v2: new V2Client(opts), calls };
}

/** What an iterator gives, and the error it ends with. */
async function walk<T>(items: AsyncGenerator<T>): Promise<{ seen: T[]; error: unknown }> {
  const seen: T[] = [];
  try {
    for await (const item of items) seen.push(item);
  } catch (error) {
    return { seen, error };
  }
  return { seen, error: undefined };
}

const page = (cursor: unknown) => ({
  transactions: [{ id: 't' }],
  pagination: { has_more: true, after_id: cursor, before_id: cursor },
});

describe('more transactions without a new cursor', () => {
  const start = { transactions_before_id: 't0' };
  it.each([[[null]], [[undefined]], [['']], [['t1', 't1']], [['t1', 't2', 't1']]])(
    'are an error: %j',
    async (cursors) => {
      for (const open of [
        ({ v1 }: ReturnType<typeof clients>) => v1.transactions.listAllForAccount('a1'),
        ({ v2 }: ReturnType<typeof clients>) => v2.transactions.listAllForAccount('a1'),
        ({ v2 }: ReturnType<typeof clients>) => v2.transactions.listAllForAccount('a1', start),
      ]) {
        const c = clients(...cursors.map(page));
        const { seen, error } = await walk(open(c));
        expect(error).toBeInstanceOf(TransportError);
        expect((error as TransportError).errorCode).toBe('INVALID_RESPONSE');
        expect(seen).toHaveLength(cursors.length);
        expect(c.calls).toHaveLength(cursors.length);
      }
    },
  );

  it('are an error when the cursor is the one the caller started from', async () => {
    const { v2, calls } = clients(page('t0'));
    const { error } = await walk(
      v2.transactions.listAllForAccount('a1', { transactions_after_id: 't0' }),
    );
    expect(error).toBeInstanceOf(TransportError);
    expect(calls).toHaveLength(1);
  });
});

describe('an empty page', () => {
  it('ends the accounts', async () => {
    const accounts = (...ids: string[]) => ({
      accounts: ids.map((id) => ({ id })),
      pagination: { total_pages: 9 },
    });
    for (const version of ['v1', 'v2'] as const) {
      const c = clients(accounts('a1'), accounts());
      const { seen, error } = await walk(c[version].accounts.listAll());
      expect(error).toBeUndefined();
      expect(seen).toHaveLength(1);
      expect(c.calls).toHaveLength(2);
    }
  });

  it('ends the sync sessions', async () => {
    const { v2, calls } = clients({ sessions: [{ id: 's1' }] }, { sessions: [] });
    const { seen, error } = await walk(v2.syncSessions.listAll('a1', { limit: 1 }));
    expect(error).toBeUndefined();
    expect(seen).toHaveLength(1);
    expect(calls).toHaveLength(2);
  });
});

describe('a page size below one', () => {
  it.each([0, -1, Number.NaN])('is refused before anything is sent: %d', async (size) => {
    const { v1, v2, calls } = clients();
    for (const refused of [
      walk(v2.syncSessions.listAll('a1', { limit: size })),
      walk(v1.accounts.listAll({ per_page: size })),
      walk(v2.accounts.listAll({ per_page: size })),
      walk(v2.transactions.listAllForAccount('a1', { per_page: size })),
    ]) {
      expect((await refused).error).toBeInstanceOf(ConfigError);
    }
    for (const refused of [
      v2.syncSessions.list('a1', { limit: size }),
      v2.transactions.bulk({ account_ids: ['a1'], per_page: size }),
      v2.transactions.search({ q: 'x', limit: size }),
      v2.transactions.search({ q: 'x', per_page: size }),
    ]) {
      await expect(refused).rejects.toBeInstanceOf(ConfigError);
    }
    expect(calls).toHaveLength(0);
  });
});
