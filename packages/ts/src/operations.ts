/**
 * Every operation the SDK calls and every parameter name it may send with it.
 * bin/check_parity.py compares this table with the API description in spec/, and
 * {@link call} sends nothing that is not in it.
 */

import { ConfigError, TransportError } from './errors.js';
import type { ResponseEnvelope, Transport } from './transport.js';

export const OPERATIONS = {
  'GET /status': [],
  'GET /whoami': [],
  'GET /v1/accounts': ['page', 'per_page', 'sort', 'include'],
  'GET /v1/accounts/{accountId}': [],
  'GET /v1/accounts/{accountId}/transactions': [
    'start_date',
    'end_date',
    'scope',
    'page',
    'per_page',
    'transactions_after_id',
    'transactions_before_id',
  ],
  'GET /v1/transactions/{transactionId}': [],
  'GET /v2/status': [],
  'GET /v2/whoami': [],
  'GET /v2/accounts': ['page', 'per_page', 'sort', 'include'],
  'GET /v2/accounts/{accountId}': [],
  'POST /v2/accounts/{accountId}/sync': [],
  'GET /v2/accounts/{accountId}/transactions': [
    'start_date',
    'end_date',
    'scope',
    'page',
    'per_page',
    'transactions_after_id',
    'transactions_before_id',
    'transaction_date_after',
    'transaction_date_before',
    'created_after',
    'updated_after',
    'amount_min',
    'amount_max',
    'amount',
    'status',
    'category_id',
    'counterparty_id',
    'q',
    'type',
    'reference_code',
    'external_service_id',
  ],
  'GET /v2/accounts/{accountId}/transactions/export': [
    'format',
    'bom',
    'start_date',
    'end_date',
    'transaction_date_after',
    'transaction_date_before',
    'created_after',
    'updated_after',
    'amount_min',
    'amount_max',
    'amount',
    'status',
    'category_id',
    'counterparty_id',
    'q',
    'type',
    'reference_code',
    'external_service_id',
  ],
  'POST /v2/accounts/{accountId}/transactions/sync': ['count', 'cursor'],
  'GET /v2/accounts/{accountId}/sync_sessions': ['status', 'limit', 'offset'],
  'GET /v2/accounts/{accountId}/sync_sessions/{sessionId}': [],
  'POST /v2/transactions/sync': ['tesote_account_id', 'count', 'cursor'],
  'POST /v2/transactions/bulk': ['account_ids', 'page', 'per_page', 'start_date', 'end_date'],
  'GET /v2/transactions/search': [
    'q',
    'tesote_account_id',
    'page',
    'per_page',
    'start_date',
    'end_date',
    'transaction_date_after',
    'transaction_date_before',
    'created_after',
    'updated_after',
    'amount_min',
    'amount_max',
    'amount',
    'status',
    'category_id',
    'counterparty_id',
    'type',
    'reference_code',
    'external_service_id',
  ],
  'GET /v2/transactions/{transactionId}': [],
} as const satisfies Record<string, readonly string[]>;

export type Operation = keyof typeof OPERATIONS;

export interface CallOptions {
  /** Path ids, in the order the path has them. */
  ids?: readonly string[];
  /** Sent in the query of a GET and in the body of anything else. */
  params?: object;
  /** The key a JSON answer must have; without it the answer is not the one the SDK knows. */
  expects?: string;
  responseType?: 'auto' | 'text';
  cacheTtl?: number;
  retrySafe?: boolean;
  idempotencyKey?: string;
}

export function invalidArgument(message: string): ConfigError {
  return new ConfigError({ errorCode: 'INVALID_ARGUMENT', message });
}

export async function call<T>(
  transport: Transport,
  operation: Operation,
  opts: CallOptions = {},
): Promise<ResponseEnvelope<T>> {
  const [method, template] = operation.split(' ') as [string, string];
  const params = definedParams(operation, opts.params ?? {});
  const res = await transport.request<T>({
    method,
    path: fillPath(template, opts.ids ?? []),
    ...(method === 'GET' ? { query: params } : { body: params }),
    ...(opts.responseType === 'text'
      ? { responseType: 'text', headers: { Accept: '*/*' } }
      : undefined),
    ...(opts.cacheTtl !== undefined ? { cache: { ttl: opts.cacheTtl } } : undefined),
    ...(opts.retrySafe !== undefined ? { retrySafe: opts.retrySafe } : undefined),
    ...(opts.idempotencyKey !== undefined ? { idempotencyKey: opts.idempotencyKey } : undefined),
  });
  if (opts.expects !== undefined) expectKey(operation, res, opts.expects);
  return res;
}

function definedParams(
  operation: Operation,
  params: object,
): Record<string, string | number | boolean> {
  const known: readonly string[] = OPERATIONS[operation];
  const entries = Object.entries(params).filter(
    ([name, value]) => value !== undefined && (value !== null || known.includes(name)),
  );
  for (const [name] of entries) {
    if (!known.includes(name)) {
      throw invalidArgument(`${operation} has no parameter ${name}; the API would ignore it`);
    }
  }
  return Object.fromEntries(entries);
}

function fillPath(template: string, ids: readonly string[]): string {
  const rest = [...ids];
  return template.replace(/\{(\w+)\}/g, (_placeholder, name: string) => {
    const id = rest.shift();
    if (id === undefined || id === '') throw invalidArgument(`${name} is required`);
    return encodeURIComponent(id);
  });
}

function expectKey(operation: Operation, res: ResponseEnvelope<unknown>, key: string): void {
  const { data } = res;
  if (data !== null && typeof data === 'object') {
    const value = (data as Record<string, unknown>)[key];
    if (value !== undefined && value !== null) return;
  }
  throw new TransportError({
    errorCode: 'INVALID_RESPONSE',
    message: `${operation} answered ${res.status} without "${key}"`,
    httpStatus: res.status,
    requestId: res.requestId,
  });
}

/** Rows per page when neither `limit` nor `per_page` is given. */
const DEFAULT_PER_PAGE = 50;

/**
 * Give `limit`/`offset` as the `page`/`per_page` the API reads. Raises when they do not name
 * exactly one page.
 */
export function toPage<P extends { limit?: number; offset?: number }>(
  params: P,
  maxPerPage: number,
): Omit<P, 'limit' | 'offset'> & { page?: number; per_page?: number } {
  const { limit, offset, ...rest } = params;
  const paged = rest as { page?: number; per_page?: number };
  if (limit === undefined && offset === undefined) return rest;
  if (paged.page !== undefined || paged.per_page !== undefined) {
    throw invalidArgument('give page and per_page, or limit and offset, not both');
  }
  const perPage = limit ?? DEFAULT_PER_PAGE;
  const start = offset ?? 0;
  if (!Number.isInteger(perPage) || perPage < 1 || perPage > maxPerPage) {
    throw invalidArgument(`limit must be a whole number from 1 to ${maxPerPage}`);
  }
  if (!Number.isInteger(start) || start < 0 || start % perPage !== 0) {
    throw invalidArgument(`offset must be a multiple of limit (${perPage}): the API pages by page`);
  }
  return { ...rest, per_page: perPage, page: start / perPage + 1 };
}
