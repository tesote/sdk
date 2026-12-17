import { execFileSync } from 'node:child_process';
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { describe, expect, it } from 'vitest';
import {
  AccountDisabledError,
  ApiError,
  ApiKeyRevokedError,
  HistorySyncForbiddenError,
  InvalidDateRangeError,
  MutationDuringPaginationError,
  mapApiError,
  RateLimitExceededError,
  type RequestSummary,
  redactBearer,
  ServiceUnavailableError,
  type TesoteError,
  UnauthorizedError,
  UnprocessableContentError,
  WorkspaceSuspendedError,
} from '../src/errors.js';

const SUMMARY: RequestSummary = {
  method: 'GET',
  path: '/v3/accounts',
  authorization: 'Bearer abcd',
};

const cases: Array<{
  code: string;
  status: number;
  cls: typeof TesoteError;
}> = [
  { code: 'UNAUTHORIZED', status: 401, cls: UnauthorizedError },
  { code: 'API_KEY_REVOKED', status: 401, cls: ApiKeyRevokedError },
  { code: 'WORKSPACE_SUSPENDED', status: 403, cls: WorkspaceSuspendedError },
  { code: 'ACCOUNT_DISABLED', status: 403, cls: AccountDisabledError },
  { code: 'HISTORY_SYNC_FORBIDDEN', status: 403, cls: HistorySyncForbiddenError },
  { code: 'MUTATION_CONFLICT', status: 409, cls: MutationDuringPaginationError },
  { code: 'UNPROCESSABLE_CONTENT', status: 422, cls: UnprocessableContentError },
  { code: 'INVALID_DATE_RANGE', status: 422, cls: InvalidDateRangeError },
  { code: 'RATE_LIMIT_EXCEEDED', status: 429, cls: RateLimitExceededError },
];

describe('mapApiError — error_code → typed class', () => {
  for (const { code, status, cls } of cases) {
    it(`${code} → ${cls.name}`, () => {
      const err = mapApiError({
        httpStatus: status,
        requestId: 'req-x',
        retryAfterHeader: null,
        responseBody: '{}',
        parsedBody: { error: 'msg', error_code: code, error_id: 'eid' },
        requestSummary: SUMMARY,
        attempts: 1,
      });
      expect(err).toBeInstanceOf(cls);
      expect(err).toBeInstanceOf(ApiError);
      expect(err.errorCode).toBe(code);
      expect(err.errorId).toBe('eid');
      expect(err.httpStatus).toBe(status);
      expect(err.requestId).toBe('req-x');
      expect(err.requestSummary).toBe(SUMMARY);
    });
  }

  it('falls back to ServiceUnavailableError on bare 503', () => {
    const err = mapApiError({
      httpStatus: 503,
      requestId: null,
      retryAfterHeader: '5',
      responseBody: '',
      parsedBody: null,
      requestSummary: SUMMARY,
      attempts: 2,
    });
    expect(err).toBeInstanceOf(ServiceUnavailableError);
    expect(err.retryAfter).toBe(5);
    expect(err.attempts).toBe(2);
  });

  it('prefers envelope retry_after over header', () => {
    const err = mapApiError({
      httpStatus: 429,
      requestId: null,
      retryAfterHeader: '10',
      responseBody: '',
      parsedBody: { error_code: 'RATE_LIMIT_EXCEEDED', retry_after: 42 },
      requestSummary: SUMMARY,
      attempts: 1,
    });
    expect(err.retryAfter).toBe(42);
  });

  it('preserves all required fields', () => {
    const err = mapApiError({
      httpStatus: 422,
      requestId: 'r1',
      retryAfterHeader: null,
      responseBody: '{"error":"x","error_code":"UNPROCESSABLE_CONTENT","error_id":"eid"}',
      parsedBody: { error: 'x', error_code: 'UNPROCESSABLE_CONTENT', error_id: 'eid' },
      requestSummary: SUMMARY,
      attempts: 3,
    });
    expect(err.errorCode).toBe('UNPROCESSABLE_CONTENT');
    expect(err.message).toBe('x');
    expect(err.httpStatus).toBe(422);
    expect(err.requestId).toBe('r1');
    expect(err.errorId).toBe('eid');
    expect(err.responseBody).toBe(
      '{"error":"x","error_code":"UNPROCESSABLE_CONTENT","error_id":"eid"}',
    );
    expect(err.requestSummary).toBe(SUMMARY);
    expect(err.attempts).toBe(3);
  });
});

describe('redactBearer', () => {
  it('keeps only the last 4 chars', () => {
    expect(redactBearer('sk_super_secret_abcd')).toBe('Bearer abcd');
  });

  it('redacts short tokens entirely', () => {
    expect(redactBearer('abc')).toBe('Bearer <redacted>');
  });
});

describe('built package entry points', () => {
  it('shares client and error identities in both module formats', () => {
    const directory = mkdtempSync(join(tmpdir(), 'tesote-sdk-'));
    try {
      // why: a bare `npm` is a .cmd shim on Windows, which execFileSync cannot launch without
      // a shell; the npm JavaScript entry point runs on the current node binary everywhere.
      const npmCli = process.env.npm_execpath;
      if (npmCli === undefined) {
        throw new Error('npm_execpath is not set: run this test through npm test.');
      }
      execFileSync(process.execPath, [npmCli, 'run', 'build', '--', '--out-dir', directory], {
        stdio: 'pipe',
      });
      writeFileSync(join(directory, 'package.json'), '{"type":"module"}');
      const manifest = JSON.parse(readFileSync('package.json', 'utf8'));
      expect(manifest.engines.node).toBe('>=18');
      expect(manifest.files).toContain('dist');
      for (const [entry, path] of [
        ['.', 'index'],
        ['./v1', 'v1/index'],
        ['./v2', 'v2/index'],
      ] as const) {
        expect(manifest.exports[entry]).toEqual({
          types: `./dist/${path}.d.ts`,
          import: `./dist/${path}.js`,
          require: `./dist/${path}.cjs`,
        });
      }
      const script = `
        import assert from 'node:assert/strict';
        import { createRequire } from 'node:module';
        import { pathToFileURL } from 'node:url';
        import { join } from 'node:path';
        const [dir, format] = process.argv.slice(1);
        const require = createRequire(import.meta.url);
        const load = async (name) => format === 'esm'
          ? import(pathToFileURL(join(dir, name + '.js')).href)
          : require(join(dir, name + '.cjs'));
        const root = await load('index');
        const exported = (namespace, name, label) => {
          assert.equal(typeof namespace[name], 'function', format + ' ' + label + ' exports ' + name);
          return namespace[name];
        };
        const ConfigError = exported(root, 'ConfigError', 'root');
        const NetworkError = exported(root, 'NetworkError', 'root');
        for (const version of ['v1', 'v2']) {
          const sub = await load(version + '/index');
          const name = version === 'v1' ? 'V1Client' : 'V2Client';
          const Client = exported(root, name, 'root');
          assert.equal(exported(sub, name, version), Client, format + ' ' + name);
          assert.ok(new Client({apiKey: 'k'}) instanceof Client);
          assert.throws(() => new Client({apiKey: ''}), ConfigError);
          const mappings = {
            UNAUTHORIZED: 'UnauthorizedError', API_KEY_REVOKED: 'ApiKeyRevokedError',
            WORKSPACE_SUSPENDED: 'WorkspaceSuspendedError', ACCOUNT_DISABLED: 'AccountDisabledError',
            HISTORY_SYNC_FORBIDDEN: 'HistorySyncForbiddenError', ACCOUNT_NOT_FOUND: 'AccountNotFoundError',
            TRANSACTION_NOT_FOUND: 'TransactionNotFoundError', SYNC_SESSION_NOT_FOUND: 'SyncSessionNotFoundError',
            PAYMENT_METHOD_NOT_FOUND: 'PaymentMethodNotFoundError', TRANSACTION_ORDER_NOT_FOUND: 'TransactionOrderNotFoundError',
            BATCH_NOT_FOUND: 'BatchNotFoundError', BANK_CONNECTION_NOT_FOUND: 'BankConnectionNotFoundError',
            MUTATION_CONFLICT: 'MutationDuringPaginationError', INVALID_ORDER_STATE: 'InvalidOrderStateError',
            SYNC_IN_PROGRESS: 'SyncInProgressError', UNPROCESSABLE_CONTENT: 'UnprocessableContentError',
            INVALID_DATE_RANGE: 'InvalidDateRangeError', INVALID_CURSOR: 'InvalidCursorError',
            INVALID_COUNT: 'InvalidCountError', INVALID_LIMIT: 'InvalidLimitError', INVALID_QUERY: 'InvalidQueryError',
            MISSING_DATE_RANGE: 'MissingDateRangeError', BANK_SUBMISSION_ERROR: 'BankSubmissionError',
            VALIDATION_ERROR: 'ValidationError', BATCH_VALIDATION_ERROR: 'BatchValidationError',
            RATE_LIMIT_EXCEEDED: 'RateLimitExceededError', SYNC_RATE_LIMIT_EXCEEDED: 'SyncRateLimitExceededError',
            BANK_UNDER_MAINTENANCE: 'BankUnderMaintenanceError', INTERNAL_ERROR: 'InternalServerError'
          };
          for (const [code, errorName] of Object.entries(mappings)) {
            const ErrorClass = exported(root, errorName, 'root');
            const client = new Client({apiKey: 'k', fetch: async () => new Response(
              JSON.stringify({error_code: code, error: 'denied'}),
              {status: 400, headers: {'content-type': 'application/json'}}
            )});
            await assert.rejects(client.accounts.list(), ErrorClass, code);
          }
          const network = new Client({apiKey: 'k', retryPolicy: {maxAttempts: 1},
            fetch: async () => { throw new Error('network failure'); }});
          await assert.rejects(network.accounts.list(), NetworkError);
        }
      `;
      for (const format of ['esm', 'cjs']) {
        execFileSync(process.execPath, ['--input-type=module', '-e', script, directory, format], {
          stdio: 'pipe',
        });
      }
    } finally {
      rmSync(directory, { recursive: true, force: true });
    }
  }, 60000);
});
