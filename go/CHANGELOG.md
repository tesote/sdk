# Changelog

All notable changes to this SDK are documented here. Format: [Keep a Changelog](https://keepachangelog.com/en/1.1.0/). Versioning: [SemVer](https://semver.org/spec/v2.0.0.html).

## 0.3.0 - 2026-12-29

### Fixed

- The opt-in cache is separate per credential: the API key, or the `Authorization` in the
  `ExtraHeaders` of a request. Please update if one process uses more than one.
- A search sends the account, `limit` and `offset` as the API reads them. `limit` and
  `offset` name a page, so `offset` is a multiple of `limit`; the same holds for bulk.
  `total` is the total of the search.
- `BulkResults` of a bulk fetch and `SyncSessions` of `SyncSessions.List` have the rows
  the API sends, with limit, offset and "has more".
- Reading one account or one transaction returns the record.
- The models still read `bulk_results` and `sync_sessions`, the names that 0.2.0 has for
  `results` and `sessions`.
- `Transactions.SyncLegacy` takes the account in `SyncOptions.AccountID`, which it
  needs.
- A request is sent again after 502, 503, 504, a timeout or a lost connection only when
  a second run changes nothing: `GET` and `HEAD`, bulk, and `Transactions.Sync` with a
  cursor of an earlier page. A sync without a cursor, an account sync and any other
  request are sent once. A 429 is repeated for every request.
- `QUERY_TIMEOUT` and `SYNC_RATE_LIMIT_EXCEEDED` are not repeated.
- A `Retry-After` of up to 60 seconds is waited for in full, to the part of a second.
  After a longer one the error comes at once, with `RetryAfter`.
- A 2xx answer that is not JSON, whatever media type it names, or that lacks a part of
  what the call returns or has something else in its place, is an `*APIError` with the
  code `DECODE_ERROR`, not an empty result, and is not cached. In a bulk fetch that
  holds for every account.
- A call without a deadline in its context gets 30 seconds per attempt, unless
  `Options.HTTPClient` is your own.
- A cache hit fills `Out`.
- Every mutation has a `Content-Type`, also without a body; `Accounts.Sync` works.
- A timeout while the body is read matches `ErrTimeout`.
- A mutation that is not safe to repeat is also sent once by `net/http`, when a kept-alive
  connection drops. Without a `Body` it sends an empty JSON object.
- `Transactions.Search` takes an `AccountID` alone. A page, `StartDate` and `EndDate` are no
  filter to the API; alone they return `*ConfigError`.

### Changed

- **Type change:** the fields of `SyncPerformance` are `*float64`, nil until the API has
  measured them; before, a measured score could not be read and a missing one was 0.
- An argument the API would ignore returns `*ConfigError` before anything is sent: scope
  and cursors in a search; scope, pages and cursors in an export;
  `IncludeRunningBalance: true` in a sync, which a setting of the workspace decides.
- A negative `PerPage` or `Limit`, a negative `RetryPolicy.MaxAttempts` and one name
  given twice with different values return `*ConfigError` before anything is sent. A
  zero means the default, as before.
- `Idempotency-Key` is still sent, for tracing. The API does not read it.

### Added

- Fields `Description2`, `ExternalIdentifier`, `Email`, `TotalCapped`, `CursorUsed`,
  `CursorResolvedFrom`, `IntercompanyTransfer`, `BalanceSync`, the `Pagination` of a
  search and the page numbers of a bulk result.
- `TransactionsFilter.ExternalServiceID`; `ExportOptions.BOM`; `BulkOptions.StartDate`
  and `EndDate`.
- Errors `ErrQueryTimeout` (also `ErrServiceUnavailable` and a
  `*ServiceUnavailableError`), `ErrInvalidStatus`, `ErrForbiddenAccountScope`,
  `ErrForbiddenActionScope`, `ErrAccountNotSyncable` (also `ErrUnprocessableContent` and
  an `*UnprocessableContentError`), each with its typed error.
- `RequestOptions.RetrySafe` and `RequiredKeys`, for requests you send with `Client.Do`
  yourself.

### Deprecated

- `TransactionOrders`, `Batches` and `PaymentMethods`: the API no longer has these
  endpoints, and no others replace them. Every method returns `*EndpointRemovedError`
  without a request.

## 0.2.0 - 2026-04-28

### Added

- Full v1 + v2 endpoint surface (35 endpoints). v1: `accounts.List/Get`,
  `transactions.ListForAccount/Get`, `status.Status/Whoami`. v2: `accounts.List/Get/Sync`,
  `transactions.ListForAccount/Get/Sync/SyncLegacy/Bulk/Search/Export`,
  `sync_sessions.List/Get`, `transaction_orders.List/Get/Create/Submit/Cancel`,
  `batches.Create/Show/Approve/Submit/Cancel`,
  `payment_methods.List/Get/Create/Update/Delete`, `status.Status/Whoami`.
- Typed model structs in `models.go` for every payload: `Account`, `Transaction`,
  `SyncTransaction`, `SyncResult`, `SyncSession`, `TransactionOrder`,
  `PaymentMethod`, `BatchSummary`, plus envelope and pagination types — all
  with `json:"snake_case"` tags.
- 21 new typed errors mapped from `error_code`: `*AccountNotFoundError`,
  `*TransactionNotFoundError`, `*SyncSessionNotFoundError`,
  `*PaymentMethodNotFoundError`, `*TransactionOrderNotFoundError`,
  `*BatchNotFoundError`, `*BankConnectionNotFoundError`, `*InvalidCursorError`,
  `*InvalidCountError`, `*InvalidLimitError`, `*InvalidQueryError`,
  `*MissingDateRangeError`, `*SyncInProgressError`, `*SyncRateLimitExceededError`,
  `*BankUnderMaintenanceError`, `*ValidationError`, `*InvalidOrderStateError`,
  `*BankSubmissionError`, `*BatchValidationError`, `*InternalError`, plus
  `Err*` sentinels for each.
- `Transport.RequestRaw` for non-JSON responses (CSV/JSON export).

### Changed

- All `ErrNotImplemented` returns replaced with real implementations across
  `v1` and `v2` packages.

## 0.1.1 - 2026-04-28

### Changed

- Module relocated from `packages/go/` to repo-root `go/` so
  `proxy.golang.org` can resolve `github.com/tesote/sdk/go`. Submodule tags
  follow the Go-toolchain `go/vX.Y.Z` format. No source-level changes from
  0.1.0; consumers can pin either version.

## 0.1.0 - 2026-04-28

### Added

- Initial Go SDK scaffold under `go/`.
- `tesote.Client` transport with bearer auth, exp-backoff retries (3 attempts, 250ms base, 8s cap), rate-limit header capture (`LastRateLimit()`), auto-generated UUIDv4 idempotency keys for mutations, request-id propagation, opt-in TTL LRU cache via `CacheBackend`, bearer redaction.
- Typed error hierarchy mirroring `docs/architecture/errors.md`: sentinels (`ErrUnauthorized`, `ErrRateLimitExceeded`, etc.) plus rich `*APIError` subtypes (`*RateLimitExceededError`, `*WorkspaceSuspendedError`, ...) and transport errors (`*NetworkError`, `*TimeoutError`, `*TLSError`).
- `v1`, `v2` packages with per-resource service stubs.
- Test coverage for transport (httptest) and errors (every `error_code` -> typed mapping).

### Removed

- v3 client surface (will return as a separate release once the upstream OpenAPI is finalized).
