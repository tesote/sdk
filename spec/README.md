# spec/

The API contract that every SDK is checked against. Public: no ticket numbers, no source-file names; `bin/vendor_spec.py` refuses a document with one, and has the sample references that only look like a ticket by name.

| File | What it is |
|---|---|
| `v1.openapi.yaml`, `v2.openapi.yaml` | Copies of the descriptions the API serves. Each header has the SHA-256 of its source |
| `error_codes.txt` | Every `error_code` the API sends |
| `parity.yaml` | Written by hand: the methods and error classes every SDK has, and under `contract` how the models map to the description, with every exception and its reason |

`bin/check_parity.py` reads all of them. For each SDK it takes the operations table, the keys an answer must have, the models and the error dispatcher from the source and fails on:

- an operation, parameter name or response field that the description does not have; parameters of the query and of the body are compared apart, response fields for every route by itself, the entries of its lists included
- one that the description or `undocumented` has and the SDK leaves out
- a key that an answer must have and the description does not, or that is a list, an object or a number in one and not in the other
- a field beside the list or object that an answer is for, when the table of keys leaves it out
- an object in an answer that `parity.yaml` compares with no model
- an API path written outside the operations table, or a request that goes around it
- an error code that the dispatcher gives no class, or another one
- an exception in `parity.yaml` that is no longer needed

That a parameter of the table is really sent is for the tests of each SDK: one sets every option of every method and compares what goes over the wire with the table. `bin/test-check.sh` changes the description and the sources, and expects each of these to fail.

## Refresh

```sh
bin/vendor_spec.py <v1.yaml> <v2.yaml> <error codes file>
bin/check_parity.py
```

The first takes the documents the API serves and the file that lists its error codes. The second then lists what the SDKs have to change. When the resources or the errors change, update `docs/architecture/resources.md` or `docs/architecture/errors.md` in the same PR.
