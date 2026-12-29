# Resources

Endpoint inventory the SDK must expose, by API version. **Only client-facing, API-key-authenticated endpoints.** Anything requiring session-cookie auth, admin scope, or internal-only access is excluded.

## v1 — `/api/v1`

Read-only foundation.

| Resource     | Methods                 | Endpoint |
|--------------|-------------------------|----------|
| Status       | `status`, `whoami`      | `GET /status`, `GET /whoami` |
| Accounts     | `list`, `get`           | `GET /accounts`, `GET /accounts/:id` |
| Transactions | `listForAccount`, `get` | `GET /accounts/:id/transactions`, `GET /transactions/:id` |

## v2 — `/api/v2`

Adds sync, export, bulk and search. v1 surface still works at `/v1`.

| Resource      | Methods                                                     | Notes |
|---------------|-------------------------------------------------------------|-------|
| Accounts      | `list`, `get`, `sync`                                       | `POST /accounts/:id/sync` starts a bank sync |
| Transactions  | `listForAccount`, `get`, `export`, `sync`, `bulk`, `search` | `bulk` and `search` non-nested. The older `POST /transactions/sync` takes the account in the body (`syncLegacy`) |
| Sync sessions | `list`, `get`                                               | scoped under an account |
| Status        | `status`, `whoami`                                          | |

The API no longer has these. Their methods stay and raise `EndpointRemovedError`, without a request:

| Resource           | Methods |
|--------------------|---------|
| Transaction orders | `list`, `get`, `create`, `submit`, `cancel` |
| Batches            | `create`, `get`, `approve`, `submit`, `cancel` |
| Payment methods    | `list`, `get`, `create`, `update`, `delete` |

Not in the SDKs yet: `/intercompany_transfers`.

## Out of scope (do not expose)

- `ApplicationController` cookie-auth endpoints (marketing/dashboard app).
- Active Admin routes.
- Internal `/sms_forwarder/*`, `/integration_scanning/*` routes.
- Anything that `spec/v1.openapi.yaml` and `spec/v2.openapi.yaml` do not have.
