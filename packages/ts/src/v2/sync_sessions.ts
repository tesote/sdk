import type {
  SyncSession,
  SyncSessionListResponse,
  SyncSessionStatus,
} from '../models/sync_session.js';
import { call } from '../operations.js';
import type { Transport } from '../transport.js';

const DEFAULT_LIMIT = 50;
const MAX_LIMIT = 100;

export interface SyncSessionListParams {
  /** Default 50. The API gives at most 100 a page, also when asked for more. */
  limit?: number;
  offset?: number;
  status?: SyncSessionStatus;
}

export class V2SyncSessionsClient {
  constructor(private readonly transport: Transport) {}

  /** GET /v2/accounts/{id}/sync_sessions, newest first. */
  async list(
    accountId: string,
    params: SyncSessionListParams = {},
  ): Promise<SyncSessionListResponse> {
    const res = await call<{ total: number; sessions: SyncSession[] }>(
      this.transport,
      'GET /v2/accounts/{accountId}/sync_sessions',
      { ids: [accountId], params },
    );
    const sessions = res.data.sessions.map(readSession);
    const limit = Math.min(params.limit ?? DEFAULT_LIMIT, MAX_LIMIT);
    return {
      total: res.data.total,
      sessions,
      sync_sessions: sessions,
      limit,
      offset: params.offset ?? 0,
      has_more: sessions.length >= limit,
    };
  }

  /** Async iterator paging through every sync session for an account. */
  async *listAll(
    accountId: string,
    params: SyncSessionListParams = {},
  ): AsyncGenerator<SyncSession, void, void> {
    let offset = params.offset ?? 0;
    while (true) {
      const page = await this.list(accountId, { ...params, offset });
      yield* page.sync_sessions;
      if (!page.has_more || page.sync_sessions.length === 0) return;
      offset += page.sync_sessions.length;
    }
  }

  /** GET /v2/accounts/{id}/sync_sessions/{session_id} */
  async get(accountId: string, sessionId: string): Promise<SyncSession> {
    const res = await call<SyncSession>(
      this.transport,
      'GET /v2/accounts/{accountId}/sync_sessions/{sessionId}',
      { ids: [accountId, sessionId] },
    );
    return readSession(res.data);
  }
}

/** The API leaves out a key that has no value, and sends the two scores as text. */
function readSession(raw: SyncSession): SyncSession {
  const performance = raw.performance ?? null;
  return {
    ...raw,
    completed_at: raw.completed_at ?? null,
    error: raw.error ?? null,
    performance:
      performance === null
        ? null
        : {
            ...performance,
            complexity_score: toNumber(performance.complexity_score),
            sync_speed_score: toNumber(performance.sync_speed_score),
          },
  };
}

function toNumber(score: number | string | null): number | null {
  return score === null ? null : Number(score);
}
