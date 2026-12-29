# Changelog

All notable changes to `tesote-sdk` (Ruby) are documented here. Format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/); versioning is
[SemVer](https://semver.org/) per the SDK's back-compat policy.

## 0.3.0 - 2026-12-29

### Fixed

- The opt-in cache is separate per credential: the API key, or the `Authorization` in the
  `extra_headers` of a request. Please update if one process uses more than one.
- A search sends the account, `limit` and `offset` as the API reads them. `limit` and
  `offset` name a page, so `offset` is a multiple of `limit`; the same holds for bulk.
  `total` is the total of the search.
- `bulk_results` of a bulk fetch and `items` of `sync_sessions.list` have the rows the
  API sends, with limit, offset and "has more". The enumerators read every page,
  backwards too.
- Reading one account or one transaction returns the record.
- `from_hash` still reads `bulk_results` and `sync_sessions`, the names that 0.2.0 has
  for `results` and `sessions`.
- `transactions.sync_legacy` takes `account_id`, which it needs.
- A request is sent again after 502, 503, 504, a timeout or a lost connection only when
  a second run changes nothing: `GET` and `HEAD`, bulk, and `transactions.sync` with a
  cursor of an earlier page. A sync without a cursor, an account sync and any other
  request are sent once. A 429 is repeated for every request.
- `QUERY_TIMEOUT` and `SYNC_RATE_LIMIT_EXCEEDED` are not repeated.
- A `Retry-After` of up to 60 seconds is waited for in full, to the part of a second.
  After a longer one the error comes at once, with `retry_after`.
- A mutation that succeeds clears its cached answers, also when its own cannot be read.
- A 2xx answer that is not JSON, whatever media type it names, or that lacks a part of
  what the call returns or has something else in its place, is `TransportError` with the
  code `INVALID_RESPONSE`, not an empty result, and is not cached. In a bulk fetch that
  holds for every account.
- The enumerators never ask for a page twice. They end with an empty page, and raise
  `TransportError` when the API has more and names no new cursor.
- The scores in `performance` are numbers or `nil`.
- A request is sent as often as the retry rules of the SDK say; `Net::HTTP` adds none of
  its own.
- `sync_sessions.each_page` reads the `limit` of its query; `page_size:` is another name
  for it.
- `transactions.search` takes an `account_id` alone. A page, `start_date` and `end_date` are
  no filter to the API; alone they raise `ArgumentError`.

### Changed

- An argument the API would ignore raises `ConfigError` before anything is sent: scope
  and cursors in a search; scope, pages and cursors in an export;
  `include_running_balance` in a sync, which a setting of the workspace decides.
- A `per_page`, `limit` or `page_size` below 1, a `max_attempts` below 1 and one name
  given twice with different values raise `ConfigError` before anything is sent.
- `Idempotency-Key` is still sent, for tracing. The API does not read it.
- `sync` and `sync_legacy` are sent once without a cursor of an earlier page, also with
  `retry_safe: true` in `opts`. Anything in `options:` raises `ConfigError`: the API
  never read it.
- The client keeps its own frozen copy of the API key, so `transport.api_key` cannot be
  changed in place.

### Added

- Fields `description_2`, `external_identifier`, `email`, `total_capped`, `cursor_used`,
  `cursor_resolved_from`, `intercompany_transfer`, `balance_sync`, the `pagination` of a
  search and the page numbers of a bulk result.
- `external_service_id` filter; `bom` for `transactions.export`; `start_date` and
  `end_date` for `transactions.bulk`.
- Errors `QueryTimeoutError` (a `ServiceUnavailableError`), `InvalidStatusError`,
  `ForbiddenAccountScopeError`, `ForbiddenActionScopeError`, `AccountNotSyncableError`
  (an `UnprocessableContentError`).
- `retry_safe:` and `required_keys:` in the options of the transport, for requests you send
  through the transport yourself.

### Deprecated

- `transaction_orders`, `batches` and `payment_methods`: the API no longer has these
  endpoints, and no others replace them. Every method raises `EndpointRemovedError`
  without a request.

## 0.2.0 - 2026-04-28

### Added

- Full v1 + v2 endpoint surface (35 endpoints total). v1 retains 6
  read-only endpoints (status, whoami, accounts, accounts.transactions,
  transactions.get); v2 adds 29 endpoints across accounts, transactions,
  sync_sessions, transaction_orders, batches, and payment_methods.
- Typed PORO/Struct models under `TesoteSdk::Models`: `Account`,
  `Transaction`, `SyncTransaction`, `SyncResult`, `SyncSession`,
  `TransactionOrder`, `PaymentMethod`, `BatchSummary`, `BatchCreateResult`,
  `BulkResult`, `SearchResult`, `OffsetPage`, `Pagination`, `Whoami`,
  `StatusResult`, plus nested types. All are forward-compatible with
  unknown fields.
- Cursor and offset pagination helpers (`Pagination::CursorEnumerator`,
  `Pagination::OffsetEnumerator`) — used by `Accounts#each_transaction_page`,
  `Transactions#each_page_for_account`, and `SyncSessions#each_page`.
- New typed errors: `AccountNotFoundError`, `TransactionNotFoundError`,
  `SyncSessionNotFoundError`, `PaymentMethodNotFoundError`,
  `TransactionOrderNotFoundError`, `BatchNotFoundError`,
  `CategoryNotFoundError`, `CounterpartyNotFoundError`,
  `LegalEntityNotFoundError`, `WebhookNotFoundError`,
  `BankConnectionNotFoundError`, `SyncInProgressError`,
  `InvalidOrderStateError`, `MissingDateRangeError`, `InvalidCursorError`,
  `InvalidCountError`, `InvalidLimitError`, `InvalidQueryError`,
  `ValidationError`, `BatchValidationError`, `BankSubmissionError`,
  `SyncRateLimitExceededError`, `InternalServerError`,
  `BankUnderMaintenanceError`. All registered against their server
  `error_code`.
- Transport: `request_unversioned` for the unversioned `/status` and
  `/whoami` endpoints, and `request_raw` for file-download responses
  (CSV/JSON export) returning a `RawResponse` with body, content-type,
  and content-disposition.

### Changed

- `V1::Accounts#list`, `#get`, and `#list_transactions` now return typed
  `Models::AccountList`, `Models::Account`, and `Models::TransactionList`
  instead of raw hashes. Same for v2.
- The `v2/stubs.rb` placeholder file was removed; each resource now lives
  in its own file (`v2/transactions.rb`, `v2/sync_sessions.rb`,
  `v2/transaction_orders.rb`, `v2/batches.rb`, `v2/payment_methods.rb`,
  `v2/status.rb`).

## 0.1.0 - 2026-04-28

### Added

- Initial Ruby SDK scaffold.
- Versioned clients: `TesoteSdk::V1::Client`, `V2::Client`.
- Stdlib-only HTTP transport (`Net::HTTP`) with bearer auth, retries
  (exp-backoff + jitter, 3 attempts default), rate-limit header capture
  (`client.last_rate_limit`), auto-generated `Idempotency-Key` for mutations,
  request-id propagation, opt-in TTL LRU cache via `CacheBackend`,
  bearer-token redaction in logs.
- Typed error hierarchy mapping every documented `error_code` to its own
  subclass of `TesoteSdk::ApiError`; transport-level `NetworkError`,
  `TimeoutError`, `TlsError`.
- Wired endpoints: `accounts.list` and `accounts.get` on every version. All
  other resource methods raise `NotImplementedError` until subsequent releases.

### Removed

- v3 client surface (will return as a separate release once the upstream OpenAPI is finalized).
