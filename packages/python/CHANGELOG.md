# Changelog

All notable changes to `tesote-sdk` (Python) are listed here. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and the project adheres to semver per the monorepo's `docs/architecture/versioning.md`.

## 0.3.0 - 2026-12-29

### Fixed

- The opt-in cache is separate per credential: the API key, or the `Authorization` in the
  `extra_headers` of a request. Please update if one process uses more than one.
- A search sends the account, `limit` and `offset` as the API reads them. `limit` and
  `offset` name a page, so `offset` is a multiple of `limit`; the same holds for bulk.
  `total` is the total of the search.
- `bulk_results` of a bulk fetch and `sync_sessions` of `sync_sessions.list` have the
  rows the API sends, with limit, offset and "has more". The iterators read every page,
  backwards too.
- Reading one account or one transaction returns the record.
- `from_dict` still reads `bulk_results` and `sync_sessions`, the names that 0.2.0 has
  for `results` and `sessions`.
- `transactions.sync_legacy` takes `account_id`, which it needs.
- A request is sent again after 502, 503, 504, a timeout or a lost connection only when
  a second run changes nothing: `GET` and `HEAD`, bulk, and `transactions.sync` with a
  cursor of an earlier page. A sync without a cursor, an account sync and any other
  request are sent once. A 429 is repeated for every request.
- `QUERY_TIMEOUT` and `SYNC_RATE_LIMIT_EXCEEDED` are not repeated.
- A `Retry-After` of up to 60 seconds is waited for in full, to the part of a second.
  After a longer one the error comes at once, with `retry_after`.
- A 2xx answer that is not JSON, whatever media type it names, or that lacks a part of
  what the call returns or has something else in its place, is `TransportError` with the
  code `INVALID_RESPONSE`, not an empty result, and is not cached. In a bulk fetch that
  holds for every account.
- The iterators never ask for a page twice. They end with an empty page, and raise
  `TransportError` when the API has more and names no new cursor.
- The scores in `performance` are read from the text the API sends.
- A connection that breaks while the body is read raises a typed error.
- Only a `GET` or a `HEAD` is cached, whatever `cache_ttl` a request of your own has.

### Changed

- An argument the API would ignore raises `ConfigError` before anything is sent: scope
  and cursors in a search; scope, pages and cursors in an export;
  `include_running_balance` in a sync, which a setting of the workspace decides.
- A `per_page`, `limit` or `page_size` below 1, a `RetryPolicy` without an attempt and
  one name given twice with different values raise `ConfigError` before anything is
  sent. The one for `RetryPolicy` is a `ValueError` too, as before.
- `Idempotency-Key` is still sent, for tracing. The API does not read it.

### Added

- Fields `description_2`, `external_identifier`, `email`, `total_capped`, `cursor_used`,
  `cursor_resolved_from`, `intercompany_transfer`, `balance_sync`, the `pagination` of a
  search and the page numbers of a bulk result.
- `external_service_id` filter; `bom` for `transactions.export`; `start_date` and
  `end_date` for `transactions.bulk`.
- Errors `QueryTimeoutError` (a `ServiceUnavailableError`), `InvalidStatusError`,
  `ForbiddenAccountScopeError` and `ForbiddenActionScopeError` (each a
  `WorkspaceSuspendedError`, which these answers raised before),
  `AccountNotSyncableError` (an `UnprocessableContentError`).
- `retry_safe=` and `required_keys=` on `Transport.request`, for requests you send through
  the transport yourself.

### Deprecated

- `transaction_orders`, `batches` and `payment_methods`: the API no longer has these
  endpoints, and no others replace them. Every method raises `EndpointRemovedError`
  without a request.

## 0.2.0 - 2026-04-28

### Added

- Full v1 + v2 endpoint surface (35 endpoints). v1: `accounts.list/get`,
  `transactions.list_for_account/get`, `status.status/whoami`. v2:
  `accounts.list/get/sync`, `transactions.list_for_account/get/sync/sync_legacy/bulk/search/export`,
  `sync_sessions.list/get`, `transaction_orders.list/get/create/submit/cancel`,
  `batches.create/show/approve/submit/cancel`,
  `payment_methods.list/get/create/update/delete`, `status.status/whoami`.
- Frozen `@dataclass` models for every payload in `tesote_sdk.models`:
  `Account`, `Transaction`, `SyncTransaction`, `SyncDelta`, `SyncResult`,
  `SyncSession`, `TransactionOrder` (+ attempt / destination / source / fee),
  `PaymentMethod`, `BatchSummary`, `BatchCreateResult`, `BatchApproveResult`,
  `BatchSubmitResult`, `BatchCancelResult`, `AccountSyncStarted`,
  `StatusResponse`, `WhoAmI`, plus list/cursor wrappers.
- 20+ new typed exceptions mapped from `error_code`:
  `AccountNotFoundError`, `TransactionNotFoundError`, `SyncSessionNotFoundError`,
  `PaymentMethodNotFoundError`, `TransactionOrderNotFoundError`,
  `BatchNotFoundError`, `BankConnectionNotFoundError`, `SyncInProgressError`,
  `SyncRateLimitExceededError`, `BankUnderMaintenanceError`, `ValidationError`,
  `BatchValidationError`, `InvalidOrderStateError`, `InvalidCursorError`,
  `InvalidCountError`, `InvalidLimitError`, `InvalidQueryError`,
  `MissingDateRangeError`, `BankSubmissionError`, `InternalError`,
  `NotFoundError`.
- Cursor- and offset-pagination iterators (`iter_*` generators) on every
  list method.

### Removed

- `tesote_sdk/v2/_stubs.py` — every method is now wired end-to-end.

## 0.1.0 - 2026-04-28

Initial scaffold.

### Added

- `V1Client`, `V2Client` — versioned clients, side-by-side per the monorepo's versioning policy.
- Single `Transport` on stdlib `urllib.request` + `json`. Zero runtime dependencies.
  - Bearer-token auth, automatic injection.
  - Retries with exponential backoff + full jitter; defaults: 3 attempts, base 250ms, cap 8s. Configurable via `RetryPolicy`. Retries on 429 / 502 / 503 / 504 / network errors. Never retries 4xx other than 429, never retries non-idempotent timeouts without an idempotency key.
  - Auto-generated `Idempotency-Key: <uuid4>` on POST/PUT/PATCH/DELETE.
  - Rate-limit header capture exposed as `client.last_rate_limit`.
  - Request-id propagation into every typed error.
  - Opt-in TTL LRU cache via `CacheBackend` Protocol; `InMemoryLRUCache` shipped.
  - Logger callback hook with bearer-token redaction (`Bearer <last4>`).
  - Configurable `connect_timeout` (5s) and `read_timeout` (30s).
  - Default base URL `https://equipo.tesote.com/api`.
- Full typed error hierarchy in `tesote_sdk.errors`. One class per `error_code`. Required fields: `error_code`, `message`, `http_status`, `request_id`, `error_id`, `retry_after`, `response_body`, `request_summary`, `attempts`. `__cause__` preserved.
- v1: `accounts.list`, `accounts.get` wired end-to-end.
- v2: `accounts.list`, `accounts.get` wired end-to-end. Other resources stubbed.
- Test suite covering transport (mocked `urllib.request.urlopen`) and error mapping.
- `pyproject.toml` with `hatchling` build backend, optional `[test]` extras (`pytest`, `mypy`, `ruff`), no version pins.

### Removed

- v3 client surface (will return as a separate release once the upstream OpenAPI is finalized).
