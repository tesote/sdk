import type { Account, AccountListResponse } from '../models/account.js';
import type { SyncStartResponse } from '../models/sync_session.js';
import { call } from '../operations.js';
import type { Transport } from '../transport.js';
import type { AccountListParams } from '../v1/accounts.js';

export class V2AccountsClient {
  constructor(private readonly transport: Transport) {}

  async list(params: AccountListParams = {}): Promise<AccountListResponse> {
    const res = await call<AccountListResponse>(this.transport, 'GET /v2/accounts', {
      params,
      expects: 'accounts',
      cacheTtl: 60,
    });
    return res.data;
  }

  /**
   * Async iterator over every page of /v2/accounts. Yields accounts one at a time.
   */
  async *listAll(params: AccountListParams = {}): AsyncGenerator<Account, void, void> {
    let page = params.page ?? 1;
    const perPage = params.per_page ?? 50;
    while (true) {
      const res = await this.list({ ...params, page, per_page: perPage });
      for (const account of res.accounts) yield account;
      if (page >= res.pagination.total_pages) return;
      page += 1;
    }
  }

  async get(id: string): Promise<Account> {
    const res = await call<{ account: Account }>(this.transport, 'GET /v2/accounts/{accountId}', {
      ids: [id],
      expects: 'account',
      cacheTtl: 300,
    });
    return res.data.account;
  }

  /**
   * POST /v2/accounts/{id}/sync — start a bank sync; read sync_sessions for the outcome.
   * It opens a session at the bank, so it is not sent again when its answer is lost.
   */
  async sync(id: string, opts: { idempotencyKey?: string } = {}): Promise<SyncStartResponse> {
    const res = await call<SyncStartResponse>(
      this.transport,
      'POST /v2/accounts/{accountId}/sync',
      { ids: [id], expects: 'sync_session_id', ...opts },
    );
    return res.data;
  }
}
