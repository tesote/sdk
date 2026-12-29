# Changelog

All notable changes to `@tesote.com/sdk` are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and the project
adheres to semver.

## 0.3.0 - 2026-12-29

### Fixed

- The opt-in cache is separate per API key. Please update if one process uses more than
  one key.
- A search sends the account, `limit` and `offset` as the API reads them. `limit` and
  `offset` name a page, so `offset` is a multiple of `limit`; the same holds for bulk.
  `total` is the total of the search.
- `results` (also as `bulk_results`) of a bulk fetch and `sessions` (also as
  `sync_sessions`) of `syncSessions.list` have the rows the API sends, with limit,
  offset and "has more". The iterators read every page, backwards too.
- Reading one account or one transaction returns the record.
- `transactions.syncLegacy` takes `account_id` (or `tesote_account_id`), which it needs.
- A request is sent again after 502, 503, 504, a timeout or a lost connection only when
  a second run changes nothing: `GET` and `HEAD`, bulk, and `transactions.sync` with a
  cursor of an earlier page. A sync without a cursor, an account sync and any other
  request are sent once. A 429 is repeated for every request.
- `QUERY_TIMEOUT` and `SYNC_RATE_LIMIT_EXCEEDED` are not repeated.
- A `Retry-After` of up to 60 seconds is waited for in full, to the part of a second.
  After a longer one the error comes at once, with `retryAfter`.
- A mutation that succeeds clears its cached answers, also when its own cannot be read.
- A 2xx answer that is not JSON, whatever media type it names, or that lacks a part of
  what the call returns or has something else in its place, is `TransportError` with the
  code `INVALID_RESPONSE`, not an empty result, and is not cached. In a bulk fetch that
  holds for every account.
- The iterators never ask for a page twice. They end with an empty page, and raise
  `TransportError` when the API has more and names no new cursor.
- The timeout runs until the last byte of the body.
- A cached answer has the `responseType` that the request asks for.
- `transactions.export` returns the file as the API sent it.

### Changed

- **Type change:** `complexity_score`, `sync_speed_score` and `total_duration` in
  `performance` are `number | null`; the API sends null until it has measured them.
- An argument the API would ignore raises `ConfigError` before anything is sent: scope
  and cursors in a search; scope, pages and cursors in an export;
  `include_running_balance` in a sync, which a setting of the workspace decides.
- A `per_page` or `limit` below 1, a `retryPolicy` without an attempt and one name given
  twice with different values raise `ConfigError` before anything is sent.
- `Idempotency-Key` is still sent, for tracing. The API does not read it.

### Added

- Fields `description_2`, `external_identifier`, `email`, `total_capped`, `cursor_used`,
  `cursor_resolved_from`, `intercompany_transfer`, `balance_sync`, the `pagination` of a
  search and the page numbers of a bulk result.
- The new fields are always there in an answer. They are optional in the types where
  0.2.0 has none, so objects made for 0.2.0 still fit.
- `external_service_id` filter; `bom` for `transactions.export`; `start_date` and
  `end_date` for `transactions.bulk`.
- Errors `QueryTimeoutError` (a `ServiceUnavailableError`), `InvalidStatusError`,
  `ForbiddenAccountScopeError`, `ForbiddenActionScopeError`, `AccountNotSyncableError`
  (an `UnprocessableContentError`).
- `retrySafe` and `requiredKeys` in the request options of the transport, for requests you
  send through the transport yourself.

### Deprecated

- `transactionOrders`, `batches` and `paymentMethods`: the API no longer has these
  endpoints, and no others replace them. Every method raises `EndpointRemovedError`
  without a request.

## 0.2.0 - 2026-04-28

### Added

- Full v1+v2 resource surface (35 endpoints):
  - v1: `accounts.list/get/listAll`, `transactions.listForAccount/get/listAllForAccount`,
    `status.status/whoami`.
  - v2: `accounts.list/get/sync/listAll`, `transactions.listForAccount/get/export/sync/syncLegacy/bulk/search/listAllForAccount`,
    `syncSessions.list/get/listAll`, `transactionOrders.list/get/create/submit/cancel/listAll`,
    `batches.create/get/approve/submit/cancel`,
    `paymentMethods.list/get/create/update/delete/listAll`, `status.status/whoami`.
- Typed model interfaces for every payload: `Account`, `Transaction`, `SyncTransaction`,
  `SyncResult`, `SyncSession`, `TransactionOrder`, `PaymentMethod`, `BatchSummary`,
  `BulkResult`, `SearchResult`, plus pagination envelopes and request inputs.
- Cursor- and offset-pagination async iterators (`listAll*`).
- Typed errors for every API `error_code`: `AccountNotFoundError`, `TransactionNotFoundError`,
  `SyncSessionNotFoundError`, `PaymentMethodNotFoundError`, `TransactionOrderNotFoundError`,
  `BatchNotFoundError`, `BankConnectionNotFoundError`, `InvalidOrderStateError`,
  `SyncInProgressError`, `InvalidCursorError`, `InvalidCountError`, `InvalidLimitError`,
  `InvalidQueryError`, `MissingDateRangeError`, `BankSubmissionError`, `ValidationError`,
  `BatchValidationError`, `SyncRateLimitExceededError`, `BankUnderMaintenanceError`,
  `InternalServerError`, plus a generic `NotFoundError` base.

## 0.1.1 - 2026-04-28

### Changed

- First release published via GitHub Actions OIDC trusted publisher (no
  manual `npm publish`). 0.1.0 was published locally as the bootstrap.

## 0.1.0 - 2026-04-28

### Added

- Initial scaffold: `V1Client`, `V2Client`.
- Native-`fetch` transport with bearer auth, exponential-backoff retries,
  rate-limit header capture (`client.lastRateLimit`), idempotency-key
  auto-generation for mutations, request-id propagation into thrown errors,
  opt-in TTL response cache (in-memory LRU; `CacheBackend` interface).
- Full typed-error hierarchy mirroring `docs/architecture/errors.md`.
- `accounts.list()` and `accounts.get(id)` wired end-to-end on every API
  version. Other methods stubbed with signatures.

### Removed

- v3 client surface (will return as a separate release once the upstream
  OpenAPI is finalized).
