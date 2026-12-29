import { followCursor } from '../cursor.js';
import type { Transaction, TransactionListResponse } from '../models/transaction.js';
import { call } from '../operations.js';
import type { Transport } from '../transport.js';

export type { Transaction, TransactionListResponse };

export interface TransactionListParams {
  start_date?: string;
  end_date?: string;
  scope?: string;
  page?: number;
  per_page?: number;
  transactions_after_id?: string;
  transactions_before_id?: string;
}

export class V1TransactionsClient {
  constructor(private readonly transport: Transport) {}

  async listForAccount(
    accountId: string,
    params: TransactionListParams = {},
  ): Promise<TransactionListResponse> {
    const res = await call<TransactionListResponse>(
      this.transport,
      'GET /v1/accounts/{accountId}/transactions',
      { ids: [accountId], params, expects: 'transactions' },
    );
    return res.data;
  }

  /**
   * Async iterator over every page of /v1/accounts/{id}/transactions. With only
   * `transactions_before_id` it goes backwards from that transaction, newest first.
   */
  listAllForAccount(
    accountId: string,
    params: TransactionListParams = {},
  ): AsyncGenerator<Transaction, void, void> {
    return followCursor(params, (page) => this.listForAccount(accountId, page));
  }

  async get(id: string): Promise<Transaction> {
    const res = await call<{ transaction: Transaction }>(
      this.transport,
      'GET /v1/transactions/{transactionId}',
      { ids: [id], expects: 'transaction', cacheTtl: 300 },
    );
    return res.data.transaction;
  }
}
