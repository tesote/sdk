/** Following the `transactions_after_id` / `transactions_before_id` cursors. */

import { TransportError } from './errors.js';
import type {
  CursorPagination,
  Transaction,
  TransactionListResponse,
} from './models/transaction.js';

interface CursorParams {
  transactions_after_id?: string;
  transactions_before_id?: string;
}

/**
 * Yield every transaction of a cursor-paged list. With only `transactions_before_id` the walk
 * goes backwards, newest first; any other start goes forwards. No page is asked for twice: an
 * answer that has more and names no new cursor raises a TransportError.
 */
export async function* followCursor<P extends CursorParams>(
  params: P,
  fetchPage: (params: P) => Promise<TransactionListResponse>,
): AsyncGenerator<Transaction, void, void> {
  const backwards =
    params.transactions_before_id !== undefined && params.transactions_after_id === undefined;
  const name = backwards ? 'transactions_before_id' : 'transactions_after_id';
  const asked = new Set([params[name]]);
  let next = params;
  while (true) {
    const page = await fetchPage(next);
    yield* page.transactions;
    if (!page.pagination.has_more) return;
    const cursor = newCursor(page.pagination, backwards, asked);
    asked.add(cursor);
    next = { ...params, [name]: cursor };
  }
}

function newCursor(
  pagination: CursorPagination,
  backwards: boolean,
  asked: ReadonlySet<string | undefined>,
): string {
  const cursor = (backwards ? pagination.before_id : pagination.after_id) ?? '';
  if (cursor === '' || asked.has(cursor)) {
    throw new TransportError({
      errorCode: 'INVALID_RESPONSE',
      message: 'the API has more transactions and names no new cursor',
    });
  }
  return cursor;
}
