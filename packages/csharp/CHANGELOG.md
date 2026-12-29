# Changelog

All notable changes to the `Tesote.Sdk` NuGet package are documented here.

This project follows [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## 0.3.0 - 2026-12-29

### Fixed

- The opt-in cache is separate per credential: the API key, or the `Authorization` in the
  `ExtraHeaders` of a request. Please update if one process uses more than one.
- A search sends the account, `limit` and `offset` as the API reads them. `limit` and
  `offset` name a page, so `offset` is a multiple of `limit`; the same holds for bulk.
  `total` is the total of the search.
- `BulkResults` of a bulk fetch and `SyncSessions` of `SyncSessions.ListAsync` have the
  rows the API sends, with limit, offset and "has more".
- Reading one account or one transaction returns the record.
- The models still read `bulk_results` and `sync_sessions`, the names that 0.2.0 has for
  `results` and `sessions`.
- `Transactions.SyncLegacyAsync` takes the account in `SyncRequest.AccountId`, which it
  needs.
- A request is sent again after 502, 503, 504, a timeout or a lost connection only when
  a second run changes nothing: `GET` and `HEAD`, bulk, and `Transactions.SyncAsync`
  with a cursor of an earlier page. A sync without a cursor, an account sync and any
  other request are sent once. A 429 is repeated for every request.
- `QUERY_TIMEOUT` and `SYNC_RATE_LIMIT_EXCEEDED` are not repeated.
- A `Retry-After` of up to 60 seconds is waited for in full, to the part of a second.
  After a longer one the error comes at once, with `RetryAfter`.
- A mutation that succeeds clears its cached answers, also when its own cannot be read.
- A 2xx answer that is not JSON, whatever media type it names, or that lacks a part of
  what the call returns or has something else in its place, is `TransportException` with
  the code `INVALID_RESPONSE`, not an empty result, and is not cached. In a bulk fetch
  that holds for every account.
- `RequestTimeout` runs until the last byte of the body.
- Every mutation has a `Content-Type`, also without a body.
- A header in `ExtraHeaders` replaces the one of the same name that the SDK sets.
- `Transactions.SearchAsync` takes an `accountId` alone. A page, `StartDate` and `EndDate`
  are no filter to the API; alone they throw `ArgumentException`.

### Changed

- **Type change:** the numbers in `SyncSessionPerformance` are `double?`, null until the API
  has measured them; before, a session with a `performance` could not be read.
- An argument the API would ignore throws `ConfigException` before anything is sent:
  scope and cursors in a search; scope, pages and cursors in an export;
  `IncludeRunningBalance = true` in a sync, which a setting of the workspace decides.
- A `perPage` or `limit` below 1, a `RetryPolicy` without an attempt and one name given
  twice with different values throw `ConfigException` before anything is sent.
- `Idempotency-Key` is still sent, for tracing. The API does not read it.

### Added

- Fields `Description2`, `ExternalIdentifier`, `Email`, `TotalCapped`, `CursorUsed`,
  `CursorResolvedFrom`, `IntercompanyTransfer`, `BalanceSync`, the `Pagination` of a
  search and the page numbers of a bulk result.
- `ListFilters.ExternalServiceId`; `ExportAsync(accountId, ExportRequest)` with `Bom`;
  `BulkAsync(BulkRequest)` with `StartDate` and `EndDate`; `SearchAsync` with filters
  and no query.
- Errors `QueryTimeoutException` (a `ServiceUnavailableException`),
  `InvalidStatusException`, `ForbiddenAccountScopeException`,
  `ForbiddenActionScopeException`, `AccountNotSyncableException` (an
  `UnprocessableContentException`).
- `RequestOptions.RetrySafe` and `RequiredKeys`, for requests you send through the transport
  yourself.

### Deprecated

- `TransactionOrders`, `Batches` and `PaymentMethods`: the API no longer has these
  endpoints, and no others replace them. Every method throws `EndpointRemovedException`
  without a request.

## 0.2.0 - 2026-04-28

Full v1 + v2 resource surface.

### Added

- All 35 documented v1 + v2 endpoints implemented, with typed model records
  in `Tesote.Sdk.Models` (Account, Transaction, SyncTransaction, SyncSession,
  TransactionOrder, PaymentMethod, BatchSummary, etc.) — `JsonPropertyName`
  attributes preserve snake_case on the wire.
- Resource clients: `V1.{StatusClient, AccountsClient, TransactionsClient}`
  and `V2.{StatusClient, AccountsClient, TransactionsClient,
  SyncSessionsClient, TransactionOrdersClient, BatchesClient,
  PaymentMethodsClient}` — accessible as properties on `V1Client` / `V2Client`.
- New typed exceptions for every documented `error_code`:
  `AccountNotFoundException`, `TransactionNotFoundException`,
  `SyncSessionNotFoundException`, `PaymentMethodNotFoundException`,
  `TransactionOrderNotFoundException`, `BatchNotFoundException`,
  `BankConnectionNotFoundException`, `InvalidCursorException`,
  `InvalidCountException`, `InvalidLimitException`, `InvalidQueryException`,
  `MissingDateRangeException`, `SyncInProgressException`,
  `SyncRateLimitExceededException`, `BankUnderMaintenanceException`,
  `ValidationException`, `BatchValidationException`,
  `InvalidOrderStateException`, `BankSubmissionException`,
  `InternalServerException`, plus a shared `NotFoundException` base.
- `Transport.RequestRawAsync` for file-download endpoints (CSV / JSON export);
  preserves retries, rate-limit awareness, idempotency, and error mapping.
- xUnit + WireMock.Net coverage per resource: success, typed-error mapping,
  pagination, idempotency, and the 415 case.

### Changed

- `Internal.Json.DefaultOptions` no longer applies a global
  `PropertyNamingPolicy`; per-property `[JsonPropertyName]` markers keep the
  wire format stable and allow PascalCase model surfaces.

## 0.1.0 - 2026-04-28

Initial bootstrap.

### Added

- `Tesote.Sdk.csproj` targeting `net8.0` with `Nullable`, `ImplicitUsings`,
  and `TreatWarningsAsErrors` enabled. Documentation XML generated.
- `Tesote.Sdk.Transport` on `System.Net.Http.HttpClient` with:
  - Bearer token injection
  - Async-first API (every public method returns `Task<T>` and accepts a
    `CancellationToken`)
  - Retries (3 attempts, exponential backoff with jitter, 250ms base, 8s cap)
  - Rate-limit header capture via `LastRateLimit`
  - Idempotency-Key auto-generation (UUIDv4) for mutating methods
  - Request-id propagation into thrown exceptions
  - Bearer-token redaction to `Bearer ****<last4>`
  - Opt-in TTL response cache via pluggable `ICacheBackend` interface
  - `IDisposable` + `IAsyncDisposable`
- Full typed error hierarchy under `Tesote.Sdk.Errors`:
  `TesoteException`, `ApiException`, `UnauthorizedException`,
  `ApiKeyRevokedException`, `WorkspaceSuspendedException`,
  `AccountDisabledException`, `HistorySyncForbiddenException`,
  `MutationDuringPaginationException`, `UnprocessableContentException`,
  `InvalidDateRangeException`, `RateLimitExceededException`,
  `ServiceUnavailableException`, `TransportException`, `NetworkException`,
  `TesoteTimeoutException`, `TlsException`, `ConfigException`,
  `EndpointRemovedException`.
- Versioned clients: `V1Client`, `V2Client`, each exposing `Accounts.ListAsync`
  and `Accounts.GetAsync` wired end-to-end. Other resources stub with
  `NotImplementedException`.
- xUnit + WireMock.Net test suite covering transport behaviors and error
  dispatch.

### Removed

- v3 client surface (will return as a separate release once the upstream OpenAPI is finalized).

### Notes

- **Zero runtime dependencies.** HTTP, JSON, retries, caching, and
  concurrency primitives all use the .NET standard library
  (`System.Net.Http`, `System.Text.Json`, `System.Buffers`).
- No `dynamic`, no Newtonsoft.Json, no third-party HTTP client.
