# Transport

The only place that touches the network. Resource clients call `transport.request(method, path, params, body, opts)` and get parsed JSON or a typed error. Everything below is the transport's job — never duplicate in a resource client.

Between the two sits the **operations table**: every operation with the parameter names it may send, one file per SDK. A resource method names its operation (`GET /v2/transactions/search`) and never writes a path. A parameter that is not in the table raises `ConfigError` before anything is sent, because the API ignores names it does not know.

A second table has the **keys each answer must have**, each with the kind of value it holds:

| Written as | The value is |
|---|---|
| `has_more` | anything but null |
| `transactions[]` | a list whose entries are all objects |
| `account{}` | an object |
| `per_page#` | a number of 1 or more |
| `pagination.has_more` | the key `has_more` of the object `pagination` |
| `results[].account_id` | the key `account_id` of every entry of `results` |

An answer that lacks one, or has something else in its place, raises instead of reading as an empty result. `next_cursor` may be null. The body of such an operation has to be JSON, whatever media type the answer names; the only operation without keys is the export, which returns a file.

`bin/check_parity.py` compares both tables and the models with `spec/`.

## Zero runtime deps

Customers don't want a wire-protocol SDK pulling in transitive deps that conflict with their lock files. Stdlib only.

| Language   | HTTP                          | JSON                                                  |
|------------|-------------------------------|-------------------------------------------------------|
| TypeScript | native `fetch` (Node 18+)     | native `JSON`                                          |
| Python     | `urllib.request`              | `json`                                                 |
| Ruby       | `Net::HTTP`                   | `json`                                                 |
| Java       | `java.net.http.HttpClient`    | `jakarta.json` preferred; `jackson-databind` allowed if too awkward — only acceptable runtime dep across all languages |
| PHP        | ext-curl                      | `json_*`                                               |
| Go         | `net/http`                    | `encoding/json`                                        |

## Responsibilities

| Concern              | Behavior |
|----------------------|----------|
| Auth                 | Inject `Authorization: Bearer <api_key>` on every request |
| Base URL             | Configurable; default `https://equipo.tesote.com/api`; per-version path appended (`/v2/...`) |
| Content negotiation  | `Accept: application/json`; `Content-Type: application/json` on every mutation, also with an empty body (the API answers 415 otherwise) |
| User-Agent           | `tesote-sdk-<lang>/<sdk_version> (<runtime>/<runtime_version>)` — captured at client construction |
| Request ID           | Surface response `X-Request-Id` to callers and into every thrown error |
| Timeouts             | Connect 5s, read 30s; both configurable via the language's stdlib mechanism. The time runs until the last byte of the body, not the headers. Go: 30s per attempt when the context has no deadline, over the SDK's own `*http.Client` only; one that the caller brings keeps its own `Timeout` |
| Extra headers        | One given with a request replaces the SDK's own of the same name, in any case. TypeScript keeps its own `Authorization` |
| Keep-alive           | HTTP/1.1 keep-alive enabled; reuse one connection pool per `Client` instance. Per language: TS share one `Agent`/`Dispatcher`; Python single `http.client.HTTPSConnection` reused or `urllib` opener with persistent connection; Ruby `Net::HTTP.start` block / persistent instance; Java single `HttpClient` (it pools internally); PHP curl multi-handle reused; Go single `*http.Client` with `Transport.MaxIdleConnsPerHost`. |
| Lifecycle            | Each `Client` is OOP-instantiable; create as many as needed in one process. Idiomatic close: TS `client.close()` (releases agent + cache), Python `client.close()` plus `__enter__`/`__exit__` for `with`, Ruby `client.close`, Java `client.close()` (implements `AutoCloseable`), PHP `$client->close()` (`__destruct` fallback), Go `client.Close()` (releases idle connections). After `close`, calls raise `ConfigError` (or language-equivalent "closed client" error). |
| Caching              | See below |
| Retries              | See below |
| Rate-limit awareness | See below |
| Idempotency          | See below |
| Pagination           | See below |
| Logging hook         | Single callback (request → response or error). Never log the bearer token; redact to `Bearer <last4>` |

## Retries

Default: 3 retries, exponential backoff with jitter (`min(cap, base * 2^attempt) ± rand`), `base = 250ms`, `cap = 8s`. Configurable via `RetryPolicy { maxAttempts, baseDelay, maxDelay, retryOn }`. `maxAttempts` counts the first one too; less than 1 raises `ConfigError` (in Go a negative number, as 0 means the default).

A request is **retry-safe** when a second run changes nothing the first did not. The API does not read `Idempotency-Key`, so a key does not make a request safe.

| Request | Retry-safe |
|---|---|
| Any `GET` or `HEAD` | yes |
| `POST /v2/transactions/bulk` | yes: it only reads |
| Transaction sync with a `next_cursor` from an earlier page | yes: the page is the same |
| Transaction sync without a cursor, or with `now` | no: it reads and moves the position the API stored for the key, so the second run skips what the first returned |
| `POST /v2/accounts/{id}/sync` | no: it opens a session at the bank |
| Any other method, one the SDK does not know included | no, unless the caller sets the `retrySafe` option of the transport |

The resource methods decide this for the syncs themselves; an option of the caller cannot make one repeat.

| Failure | Sent again |
|---|---|
| `429 RATE_LIMIT_EXCEEDED` | any request: it is refused before the API does anything. Wait `Retry-After` in full if present, otherwise backoff |
| `502 / 503 / 504`, timeout, lost connection | retry-safe requests, with backoff |
| `503 QUERY_TIMEOUT` | never: the same query is as slow the second time |
| `429 SYNC_RATE_LIMIT_EXCEEDED` | never: the wait is longer than a retry budget; `retry_after` says how long |
| `4xx` other than 429 | never |

**`Retry-After`** comes from the header or the `retry_after` of the error envelope. The transport waits for exactly that long, parts of a second included; the field of the error has whole seconds, rounded up. Up to 60 seconds, the window of the API's rate limit, the transport waits; `maxDelay` bounds the backoff only. After a longer one the typed error is raised at once, for any status.

**The HTTP layer must not repeat a request by itself.** `net/http` sends a request with an `Idempotency-Key` again when a kept-alive connection drops, so in Go a mutation that is not retry-safe goes out with a body that cannot be read twice (`GetBody` is nil), an empty object if it has none. `Net::HTTP` has `max_retries = 0`. `fetch`, `java.net.http.HttpClient` and `SocketsHttpHandler` do not repeat a mutation; Python and PHP open a connection for each request.

When retries exhausted: raise the typed error from the last attempt with `attempts: n` attached.

## Rate-limit awareness

- Read `X-RateLimit-Remaining` / `X-RateLimit-Reset` from every response; expose as `client.lastRateLimit`.
- On `429`, raise `RateLimitExceededError` only after retries exhausted. While retrying, sleep `Retry-After` seconds, see above.
- Optional opt-in: `RateLimiter` mode that proactively slows requests when `Remaining` < threshold (e.g. 10). Off by default.

API limits: 200 req/min per API key, 400 req/min per IP.

## Caching

Only a `GET` or a `HEAD` can be cached. Two layers, both opt-in:

1. **HTTP-conditional** — for any `GET`, send `If-None-Match` / `If-Modified-Since` from the previous response when present; treat `304` as a cache hit.
2. **TTL response cache** — in-memory LRU keyed on `(base URL, credential, method, path, sorted_query)`. Default off; opt-in per resource (`client.accounts.list({ cache: { ttl: 30 } })`). A mutation that succeeds removes the entries of its path (TypeScript and Ruby: all entries), before its own answer is read. The backends of Python and Go have no way to remove an entry: there it lives as long as its TTL.

Both layers must:
- Be pluggable — accept a `CacheBackend` interface so users can drop in Redis/memcached.
- Be separate per credential: the key of an entry holds a SHA-256 of the `Authorization` value that the request sends, never a part of the value.
- Hold only whole answers: the check for the keys an answer must have comes before the store. An entry that lacks one of them, or cannot be read as the request asks, is not used.
- Bypass when caller passes `cache: false`.

## Idempotency

Every mutating endpoint (POST/PUT/PATCH/DELETE) accepts an optional `idempotencyKey` argument. Transport:

- Sends as `Idempotency-Key: <uuid>` header.
- Auto-generates UUIDv4 when the caller didn't pass one.

The API does not read the header. It is for tracing a request in logs, and it changes nothing about retries: see the table above.

## Pagination

Transaction lists use cursors, accounts, search and bulk use `page`/`per_page`, sync sessions use `limit`/`offset`. Where a method takes `limit`/`offset` and the API pages by number, they are sent as the page they name; a pair that names no page raises `ConfigError`. A page that is full counts as "there is more", because the API caps its totals.

A list read backwards with `transactions_before_id` goes on from `before_id`.

An iterator never asks for a page twice. One that uses cursors raises when `has_more` is true and the cursor is missing, empty or one it has asked for before; one that counts pages or rows ends with an empty page.

Transport exposes:

- `client.transactions.list({ ... })` → one page + cursor metadata.
- `client.transactions.listAll({ ... })` → async iterator/generator walking all pages.

Mid-iteration mutations to the underlying dataset surface as `MutationDuringPaginationError` (HTTP 409). Consumer choice: restart with the new cursor or abort.

## What the transport does NOT do

- Validation of request values — type the public methods and trust them. Server returns 422 → SDK turns into a typed error. Three things are checked before anything is sent and raise `ConfigError`: a name that is not in the operations table, a `per_page` or `limit` below 1, and one name given twice with different values.
- Business logic — no "smart" merging of paginated results, no auto-creating dependent resources.
- Persistence — no on-disk cache by default. Pluggable backend, off by default.
