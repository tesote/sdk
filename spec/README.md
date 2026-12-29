# spec/

The API contract that every SDK is checked against. Public: no ticket numbers, no source-file names.

| File | What it is |
|---|---|
| `v1.openapi.yaml`, `v2.openapi.yaml` | Copies of the descriptions the API serves. Each header has the SHA-256 of its source |
| `error_codes.txt` | Every `error_code` the API sends |
| `parity.yaml` | Written by hand: the methods and error classes every SDK has, and under `contract` how the models map to the description, with every exception and its reason |

`bin/check_parity.py` reads all of them. For each SDK it takes the operations table and the models from the source and fails on:

- an operation, parameter name or response field that the description does not have
- one that the description has and the SDK leaves out
- an API path written outside the operations table
- an error code without a class
- an exception in `parity.yaml` that is no longer needed

## Refresh

```sh
bin/vendor_spec.py <v1.yaml> <v2.yaml> <error codes file>
bin/check_parity.py
```

The first takes the documents the API serves and the file that lists its error codes, and refuses text that does not belong in a public repository. The second then lists what the SDKs have to change. When the resources or the errors change, update `docs/architecture/resources.md` or `docs/architecture/errors.md` in the same PR.
