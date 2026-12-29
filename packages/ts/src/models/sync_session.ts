/**
 * SyncSession — record of a single bank-sync attempt.
 * From GET /v2/accounts/{id}/sync_sessions and the POST /sync response.
 */

export type SyncSessionStatus = 'pending' | 'started' | 'completed' | 'failed' | 'skipped';

export interface SyncSessionError {
  type: string;
  message: string;
}

export interface SyncSessionPerformance {
  /** Each is null until it is measured. */
  total_duration: number | null;
  complexity_score: number | null;
  sync_speed_score: number | null;
}

export interface SyncSession {
  id: string;
  status: SyncSessionStatus;
  started_at: string;
  completed_at: string | null;
  transactions_synced: number;
  /** Only `syncSessions.get` has it. */
  accounts_count: number;
  /** Only present when status === 'failed'. */
  error: SyncSessionError | null;
  /** Optional metrics from the SpeedMetric association. */
  performance: SyncSessionPerformance | null;
}

export interface BalanceSync {
  /** `started`, `in_progress` or `unavailable`. */
  status: string;
}

export interface SyncStartResponse {
  message: string;
  sync_session_id: string;
  status: SyncSessionStatus;
  started_at: string;
  /** The separate sync of the balance; null when it comes with the movements. */
  balance_sync?: BalanceSync | null;
}

export interface SyncSessionListResponse {
  sync_sessions: SyncSession[];
  /**
   * The same list, under the name the API gives it. It and `total` are always there in an answer;
   * they are optional so that an object made for 0.2.0 still fits.
   */
  sessions?: SyncSession[];
  /** Sessions on this page. */
  total?: number;
  limit: number;
  offset: number;
  /** True when the page is full, so the next one can be empty. */
  has_more: boolean;
}
