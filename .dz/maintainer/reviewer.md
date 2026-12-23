# Reviewer instructions — tesote/sdk

> Read by the developerz.ai reviewer at EVERY review of this repository, from the base
> branch's tip (an edit steers reviews once it merges), as this repo's own layer of the reviewer's prompt — established by the developerz.ai maintainer agent for the maintainers of this repository.
> It refines the platform rules (a finding is cited or withheld)
> and never overrides them. Edit freely; keep it under 12,000 characters — past that it is cut.

## Stack

Seven SDKs: Go (`go`), Python, Ruby, TypeScript, Java, PHP and C# (`packages/<lang>`). The gate is `bin/check`, or `bin/check <path>...` for the SDKs a change touches: a change that does not pass it is not proven, whatever its description says.

## Review conventions

- This is a published API. Removing or renaming a public symbol, in any version, is breaking.
- Each language is implemented on its own. Differences in idiom are expected; a missing method, model or typed error is not.
- Transport owns retries, pagination, rate limits, caching, idempotency keys and request ids. Flag a resource client that repeats any of them.
- Flag raw maps returned to callers, a generic error where the API sent an `error_code`, and a bearer key that could reach a log or an error.
- No syntax newer than the runtime floors in `CLAUDE.md`, and no new runtime dependency.

## Gates that matter

- `.github/workflows/<lang>.yml` runs one SDK's matrix. A `spec/` change runs all seven.
- `bin/check_parity.py` matches method and error names from `spec/parity.yaml`. It does not read the OpenAPI snapshots or check behaviour.
- A version on `main` with no tag publishes to a public registry once its tests pass, unless its changelog entry says `unreleased`. It cannot be taken back: check the version against the changelog.

## Never flag

- Formatting and import order: each language's linter owns them.
- Similar code in two languages: sharing it is ruled out in `CLAUDE.md`.
