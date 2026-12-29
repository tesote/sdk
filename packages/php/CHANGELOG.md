# Changelog

All notable changes to `tesote/sdk` are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and the project
adheres to semver per [docs/architecture/release.md](../../docs/architecture/release.md).

## 0.3.0 - 2026-12-29

### Fixed

- The opt-in cache is separate per credential: the API key, or the `Authorization` in the
  `headers` of a request. Please update if one process uses more than one.
- A search sends the account, `limit` and `offset` as the API reads them. `limit` and
  `offset` name a page, so `offset` is a multiple of `limit`; the same holds for bulk.
  `total` is the total of the search.
- `bulkResults` of a bulk fetch and `syncSessions` of `syncSessions->listForAccount`
  have the rows the API sends, with limit, offset and "has more".
- Reading one account or one transaction returns the record.
- `fromArray` still reads `bulk_results` and `sync_sessions`, the names that 0.2.0 has
  for `results` and `sessions`.
- `transactions->sync` takes `account_id` (or `tesote_account_id`), which it needs.
- A request is sent again after 502, 503, 504, a timeout or a lost connection only when
  a second run changes nothing: `GET` and `HEAD`, bulk, and `accounts->syncTransactions`
  with a cursor of an earlier page. A sync without a cursor, an account sync and any
  other request are sent once. A 429 is repeated for every request.
- `QUERY_TIMEOUT` and `SYNC_RATE_LIMIT_EXCEEDED` are not repeated.
- A `Retry-After` of up to 60 seconds is waited for in full, to the part of a second.
  After a longer one the error comes at once, with `retryAfter`.
- A mutation that succeeds clears its cached answers, also when its own cannot be read.
- A 2xx answer that is not JSON, whatever media type it names, or that lacks a part of
  what the call returns or has something else in its place, is `TransportException` with
  the code `INVALID_RESPONSE`, not an empty result, and is not cached. In a bulk fetch
  that holds for every account.
- The scores in `performance` are numbers or `null`.
- Only a `GET` or a `HEAD` is cached, whatever `cacheTtl` a request of your own has.
- A 503 without a code of its own throws `ServiceUnavailableException`.
- A header in `headers` replaces the one of the same name that the SDK sets.

### Changed

- An argument the API would ignore throws `ConfigException` before anything is sent:
  scope and cursors in a search; scope, pages and cursors in an export;
  `include_running_balance` in a sync, which a setting of the workspace decides.
- A `per_page` or `limit` below 1, a `maxAttempts` below 1 and one name given twice with
  different values throw `ConfigException` before anything is sent.
- `Idempotency-Key` is still sent, for tracing. The API does not read it.

### Added

- Fields `description2`, `externalIdentifier`, `email`, `totalCapped`, `cursorUsed`,
  `cursorResolvedFrom`, `intercompanyTransfer`, `balanceSync`, the `pagination` of a
  search and the page numbers of a bulk result.
- `external_service_id` filter; `bom` for `accounts->exportTransactions`; `start_date`
  and `end_date` for `transactions->bulk`.
- Errors `QueryTimeoutException` (a `ServiceUnavailableException`),
  `InvalidStatusException`, `ForbiddenAccountScopeException`,
  `ForbiddenActionScopeException`, `AccountNotSyncableException` (an
  `UnprocessableContentException`).
- `retrySafe` and `requiredKeys` in the options of `Transport::request`, for requests you
  send through the transport yourself.

### Deprecated

- `transactionOrders`, `batches` and `paymentMethods`: the API no longer has these
  endpoints, and no others replace them. Every method throws `EndpointRemovedException`
  without a request.

## 0.2.0 - 2026-04-28

### Added
- Full v1 + v2 resource surface (35 endpoints): `V1\Status`, `V1\Accounts`
  (list/get/listTransactions), `V1\Transactions` (get); `V2\Status`,
  `V2\Accounts` (list/get/sync/listTransactions/syncTransactions/
  exportTransactions), `V2\Transactions` (get/sync/bulk/search),
  `V2\SyncSessions` (listForAccount/get), `V2\TransactionOrders`
  (listForAccount/get/create/submit/cancel), `V2\Batches`
  (create/get/approve/submit/cancel), `V2\PaymentMethods`
  (list/get/create/update/delete).
- Typed readonly model classes under `Tesote\Sdk\Models\` for every
  payload in the v1/v2 spec.
- New typed exception classes covering every remaining `error_code`
  (account/transaction/payment-method/order/batch not-found,
  invalid-cursor/count/limit/query, missing-date-range, sync-in-progress,
  sync-rate-limit-exceeded, bank-under-maintenance, bank-connection-not-
  found, validation, invalid-order-state, bank-submission-error,
  batch-validation-error, internal-error).
- `Transport::requestRaw()` for endpoints returning non-JSON bodies
  (transactions export).
- PHPUnit coverage: one test file per resource, plus the existing
  Transport / Errors suites.

### Removed
- `Tesote\Sdk\NotImplemented` — every resource is now wired.

## 0.1.1 - 2026-04-28

### Changed

- Dual-tag releases (`php-vX.Y.Z` + `vX.Y.Z`) so Packagist parses the
  version and indexes it alongside the cross-language tag.

## 0.1.0 - 2026-04-28

### Added
- Initial scaffold of the PHP SDK.
- `Tesote\Sdk\Transport` built on ext-curl: bearer injection, exponential
  backoff with jitter retries, rate-limit header capture, idempotency-key
  auto-generation for mutations, request-id propagation, opt-in TTL cache
  via `CacheBackend`.
- Typed exception hierarchy under `Tesote\Sdk\Errors\` covering every
  `error_code` from the API plus transport-level (`NetworkException`,
  `TimeoutException`, `TlsException`).
- `V1\Client`, `V2\Client` exposing per-resource sub-clients.
- `accounts.list()` and `accounts.get()` wired end-to-end on both
  versions; remaining resources stubbed via `NotImplemented`.
- PHPUnit, PHPStan (level 8) and php-cs-fixer dev tooling.

### Removed
- v3 client surface (will return as a separate release once the upstream OpenAPI is finalized).
