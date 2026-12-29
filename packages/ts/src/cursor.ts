/** Following the `transactions_after_id` / `transactions_before_id` cursors. */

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
 * goes backwards, newest first; any other start goes forwards.
 */
export async function* followCursor<P extends CursorParams>(
  params: P,
  fetchPage: (params: P) => Promise<TransactionListResponse>,
): AsyncGenerator<Transaction, void, void> {
  const backwards =
    params.transactions_before_id !== undefined && params.transactions_after_id === undefined;
  let next = params;
  while (true) {
    const page = await fetchPage(next);
    yield* page.transactions;
    const cursor = nextCursor(page.pagination, backwards);
    if (cursor === null) return;
    next = {
      ...params,
      [backwards ? 'transactions_before_id' : 'transactions_after_id']: cursor,
    };
  }
}

function nextCursor(pagination: CursorPagination, backwards: boolean): string | null {
  if (!pagination.has_more) return null;
  return backwards ? pagination.before_id : pagination.after_id;
}
