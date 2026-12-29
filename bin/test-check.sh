#!/usr/bin/env bash
# Exercise the scripts in an isolated fake checkout without installing toolchains, and
# pin what the Composer archive ships.
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
python=$(command -v python3)
"$python" -c 'import yaml' 2>/dev/null || python=$root/packages/python/.venv/bin/python
# The Go binary itself: a version manager's shim does not work with another HOME.
go=$(go env GOROOT 2>/dev/null)/bin/go && gocache=$(go env GOCACHE 2>/dev/null) || go=
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/repo/bin" "$tmp/repo/go" "$tmp/repo/packages/"{python,ruby,ts,java,csharp} "$tmp/tools" "$tmp/home"
cp "$root/bin/check" "$root/bin/setup" "$tmp/repo/bin/"
export HOME="$tmp/home" LOG="$tmp/log" PATH="$tmp/tools:/usr/bin:/bin"
cat > "$tmp/tools/stub" <<'STUB'
#!/usr/bin/env bash
name=${0##*/}
printf '%s:%s:%s\n' "${PWD##*/}" "$name" "$*" >> "$LOG"
if [ "${FAIL_MATCH:-}" != '' ] && [[ "$name $*" == *"$FAIL_MATCH"* ]]; then exit 42; fi
if [ "$name" = sudo ]; then shift; "$@"; exit $?; fi
if [ "$name" = apt-get ] && [ "${1:-}" = install ]; then
  for package in "$@"; do
    if [ "$package" = "${OMIT_PACKAGE:-}" ]; then continue; fi
    case "$package" in php-cli|php-curl|php-xml|php-mbstring|composer) touch "$HOME/$package" ;; esac
  done
fi
if [ "$name" = php ]; then
  for package in php-cli php-curl php-xml php-mbstring; do [ -f "$HOME/$package" ] || exit 1; done
fi
if [ "$name" = composer ]; then
  [ -f "$HOME/composer" ] || exit 1
fi
if [ "$name" = mise ]; then
  if [ "${1:-}" = install ]; then
    for tool in "$@"; do
      case "$tool" in
        php@*|composer@*) echo "unsupported mise tool: $tool" >&2; exit 1 ;;
        java@*) ln -sf stub "$HOME/.local/bin/java" ;;
        dotnet@*) ln -sf stub "$HOME/.local/bin/dotnet" ;;
        go@1.26) touch "$HOME/go-1.26" ;;
      esac
    done
    exit 0
  fi
  if [ "${1:-}" = exec ]; then
    version=$2
    if [ "$version" = go@1.26 ]; then [ -f "$HOME/go-1.26" ] || exit 1; fi
    shift
    while [ "$1" != -- ]; do shift; done
    shift
    STUB_GO_VERSION=$version "$@"
    exit $?
  fi
fi
if [ "$name" = go ] && [ "${1:-}" = install ]; then
  if [ "${STUB_GO_VERSION:-}" != go@1.26 ]; then
    echo 'golangci-lint v2.15.0 requires Go 1.26' >&2
    exit 1
  fi
  mkdir -p "$GOBIN"
  cp "$0" "$GOBIN/golangci-lint"
fi
if [ "$name" = golangci-lint ] && [ "${1:-}" = version ]; then
  echo 'golangci-lint has version 2.15.0'
fi
if [ "$name" = golangci-lint ] && [ "${1:-}" = run ]; then
  [ "${STUB_GO_VERSION:-}" = go@1.26 ] || exit 1
fi
if [ "$name" = python ] && [ "${1:-}" = -m ] && [ "${2:-}" = venv ]; then
  mkdir -p .venv/bin
  cp "$0" .venv/bin/python
  cp "$0" .venv/bin/pip
fi
STUB
chmod +x "$tmp/tools/stub"
mkdir -p "$HOME/.local/bin"
cp "$tmp/tools/stub" "$HOME/.local/bin/stub"
for name in mise go gofmt python bundle npm php composer apt-get sudo; do ln -s stub "$tmp/tools/$name"; done
cp "$tmp/tools/stub" "$tmp/repo/packages/java/gradlew"
cd "$tmp/repo"
for missing in php-xml composer; do
  rm -f "$HOME/"{php-cli,php-curl,php-xml,php-mbstring,composer}
  for package in php-cli php-curl php-xml php-mbstring composer; do
    if [ "$package" != "$missing" ]; then apt-get install "$package"; fi
  done
  if [ "$missing" = composer ]; then probe=composer; else probe=php; fi
  if "$probe" -r; then echo "incomplete install accepted: $missing" >&2; exit 1; fi
  rm -f "$HOME/"{php-cli,php-curl,php-xml,php-mbstring,composer}
  if OMIT_PACKAGE="$missing" ./bin/setup; then
    echo "setup accepted incomplete install: $missing" >&2
    exit 1
  fi
done
rm -f "$HOME/"{php-cli,php-curl,php-xml,php-mbstring,composer}
: > "$LOG"
./bin/setup
rm "$HOME/go-1.26"
./bin/setup
[ -f "$HOME/go-1.26" ] || { echo 'setup did not provision Go for installed linter' >&2; exit 1; }
[ "$(grep -c 'go:install .*golangci-lint' "$LOG")" -eq 1 ]
[ "$(grep -c 'apt-get:install' "$LOG")" -eq 1 ]
rm "$HOME/php-xml"
if FAIL_MATCH='apt-get install' ./bin/setup; then
  echo 'setup installation failure not propagated' >&2
  exit 1
fi
touch "$HOME/php-xml"
for failure in 'mise install java@temurin-17' 'php -r' 'composer install'; do
  if FAIL_MATCH="$failure" ./bin/setup; then
    echo "setup failure not propagated: $failure" >&2
    exit 1
  fi
done
: > "$LOG"
./bin/check
for expected in 'go:gofmt:-l .' 'go:go:vet ./...' 'go:go:test -race -count=1 ./...' 'go:golangci-lint:run' 'python:python:-m ruff check .' 'python:python:-m mypy src' 'python:python:-m pytest' 'ruby:bundle:exec ruby -S rubocop' 'ruby:bundle:exec ruby -S rspec' 'ts:npm:run typecheck' 'ts:npm:run lint' 'ts:npm:test' 'java:gradlew:test --no-daemon' 'repo:composer:cs-check' 'repo:composer:phpstan -- --no-progress' 'repo:composer:test -- --colors=never' 'csharp:dotnet:restore' 'csharp:dotnet:build --configuration Release --no-restore' 'csharp:dotnet:test --configuration Release --no-build' 'repo:python:bin/check_parity.py'; do
  grep -F "$expected" "$LOG" >/dev/null || { echo "missing gate: $expected" >&2; exit 1; }
done
for failure in 'go vet' 'go test' 'golangci-lint run' 'python -m ruff' 'python -m mypy' 'python -m pytest' 'bundle exec ruby -S rubocop' 'bundle exec ruby -S rspec' 'npm run typecheck' 'npm run lint' 'npm test' 'gradlew test' 'composer cs-check' 'composer phpstan' 'composer test' 'dotnet restore' 'dotnet build' 'dotnet test' 'python bin/check_parity.py'; do
  if FAIL_MATCH="$failure" ./bin/check; then
    echo "failure not propagated: $failure" >&2
    exit 1
  fi
done

# A path one SDK owns runs that SDK and parity only; anything shared or unknown runs all.
ran() { sed -nE 's/^(go|python|ruby|ts|java|csharp):.*/\1/p; s/^repo:composer:.*/php/p; s/^repo:python:.*/parity/p' "$LOG" | sort -u | tr '\n' ' '; }
expect() {
  local scope=$1 sdks=$2
  shift 2
  : > "$LOG"
  ./bin/check "$@" > "$HOME/out"
  local got
  got=$(sed -n 1p "$HOME/out")
  [ "$got" = "dz-gate-scope: $scope" ] || { echo "bin/check $*: said '$got', expected '$scope'" >&2; exit 1; }
  [ "$(ran)" = "$sdks" ] || { echo "bin/check $*: ran '$(ran)', expected '$sdks'" >&2; exit 1; }
}
every='csharp go java parity php python ruby ts '
expect narrow 'parity ts ' packages/ts/src/client.ts
expect narrow 'parity ts ' ./packages/ts
expect narrow 'go parity ' "$PWD/go/client.go"
expect narrow 'parity php ' composer.json
expect narrow 'java parity ruby ' packages/ruby/lib/a.rb packages/java/build.gradle.kts packages/ruby/lib/b.rb
expect narrow 'parity ' docs/architecture/errors.md
expect 'full_forced (spec/parity.yaml)' "$every" packages/ts/src/client.ts spec/parity.yaml
expect 'full_forced (bin/check)' "$every" bin/check
expect 'full_forced (packages/rust/lib.rs)' "$every" packages/rust/lib.rs
expect 'full_forced (packages/ts/../../spec/parity.yaml)' "$every" packages/ts/../../spec/parity.yaml
expect 'full_forced (packages/go/client.go)' "$every" packages/go/client.go
expect 'full_forced (packages/ts java/file)' "$every" 'packages/ts java/file'
expect 'full_forced (an empty path)' "$every" ''
expect 'full_forced (.)' "$every" .
expect narrow "$every" go packages/python packages/ruby packages/ts packages/java packages/php packages/csharp
(cd go && : > "$LOG" && [ "$(../bin/check client.go | sed -n 1p)" = 'dz-gate-scope: narrow' ] && [ "$(ran)" = 'go parity ' ]) ||
  { echo 'a path is not read from the directory bin/check was called in' >&2; exit 1; }

# One SDK runs beside a full gate; more than one waits for it.
if command -v flock >/dev/null 2>&1; then
  exec 8<"/tmp/tesote-sdk-check.lock"
  if flock -n 8; then
    timeout 20 ./bin/check packages/ts/a.ts >/dev/null || { echo 'a one-SDK run waited for the lock' >&2; exit 1; }
    if timeout 3 ./bin/check go packages/ts >/dev/null; then echo 'a two-SDK run ignored the lock' >&2; exit 1; fi
    flock -u 8
  fi
  exec 8<&-
fi
if FAIL_MATCH='npm test' ./bin/check packages/ts/src/client.ts; then
  echo 'narrow gate failure not propagated' >&2
  exit 1
fi

archived=$(git -C "$root" archive --worktree-attributes HEAD | tar t)
for file in composer.json LICENSE README.md packages/php/src/Transport.php; do
  grep -qx "$file" <<< "$archived" || { echo "Composer archive lacks $file" >&2; exit 1; }
done
if stray=$(grep -vE '^(composer\.json|LICENSE|README\.md|packages/|packages/php/(src/.*|\.gitignore|CHANGELOG\.md|LICENSE|README\.md|VERSION)?)$' <<< "$archived"); then
  printf 'Composer archive ships files it should not; see .gitattributes:\n%s\n' "$stray" >&2
  exit 1
fi

# The real parity check, not the stub: it reads the Go SDK, and a missing SDK fails.
"$python" "$root/bin/check_parity.py" | grep -qx '## go: OK' || { echo 'parity did not check the Go SDK' >&2; exit 1; }
mkdir -p "$tmp/no-go/bin"
cp "$root/bin/check_parity.py" "$root/bin/contract.py" "$tmp/no-go/bin/"
ln -s "$root/spec" "$root/packages" "$tmp/no-go/"
if report=$("$python" "$tmp/no-go/bin/check_parity.py" 2>/dev/null); then
  echo 'parity passed without the Go SDK' >&2
  exit 1
fi
grep -qx '## go: FAIL' <<< "$report" || { echo 'parity did not report the missing Go SDK' >&2; exit 1; }

# A ticket number never gets into spec/, wherever it is in a sentence; a sample reference does.
mkdir -p "$tmp/vendor/bin" "$tmp/vendor/spec"
cp "$root/bin/vendor_spec.py" "$tmp/vendor/bin/"
echo "CODE = 'A_CODE'" > "$tmp/vendor/codes"
vendor() {
  echo "description: $1" > "$tmp/vendor/doc"
  "$python" "$tmp/vendor/bin/vendor_spec.py" "$tmp/vendor/doc" "$tmp/vendor/doc" "$tmp/vendor/codes" >/dev/null 2>&1
}
for sentence in 'Tracks ABC-123.' 'Fixed (ABC-123)' 'ABC-123: a change' 'Seen as ABC-1F2'; do
  if vendor "$sentence"; then echo "vendor_spec took: $sentence" >&2; exit 1; fi
done
vendor 'A bank reference, as REF-001' || { echo 'vendor_spec refused a sample reference' >&2; exit 1; }

# Every difference between the SDKs and the description fails, in each of the seven: here the
# description, the manifest or the sources are changed, one at a time.
mkdir -p "$tmp/contract/bin"
cp "$root/bin/check_parity.py" "$root/bin/contract.py" "$tmp/contract/bin/"
sources() {
  rm -rf "$tmp/contract/packages" "$tmp/contract/go"
  tar -C "$root" --exclude=node_modules --exclude=vendor --exclude=.venv --exclude=.gradle --exclude=build \
    --exclude=dist --exclude=obj -c packages go | tar -C "$tmp/contract" -x
}
seven_times() {
  local change=$1 line report
  shift
  if report=$("$python" "$tmp/contract/bin/check_parity.py" 2>/dev/null); then
    echo "parity passed after: $change" >&2
    exit 1
  fi
  for line in "$@"; do
    [ "$(grep -cE -- "^    - $line\$" <<< "$report")" -eq 7 ] || {
      printf 'parity after %s: not seven times "%s"\n%s\n' "$change" "$line" "$report" >&2
      exit 1
    }
  done
}
# differs <python> <line>...: changes v1 or v2 (the description), parity (the manifest) or codes.
differs() {
  local change=$1
  shift
  rm -rf "$tmp/contract/spec"
  cp -r "$root/spec" "$tmp/contract/"
  "$python" - "$tmp/contract/spec" "$change" <<'PY'
import copy
import sys
from pathlib import Path

import yaml

spec = Path(sys.argv[1])
files = {"v1": spec / "v1.openapi.yaml", "v2": spec / "v2.openapi.yaml", "parity": spec / "parity.yaml"}
names = {name: yaml.safe_load(file.read_text()) for name, file in files.items()}
names["codes"] = (spec / "error_codes.txt").read_text().split()


def body(path, verb="post"):
    return names["v2"]["paths"][path][verb]["requestBody"]["content"]["application/json"]["schema"]["properties"]


def answer(path, verb="post", version="v2", *inside):
    """The fields of an answer, or of an object inside it, which is this route's own afterwards."""
    def resolved(schema):
        while "$ref" in schema:
            schema = names[version]["components"]["schemas"][schema["$ref"].rsplit("/", 1)[1]]
        return schema

    for status, found in names[version]["paths"][path][verb]["responses"].items():
        if str(status).startswith("2"):
            holder, key = found["content"]["application/json"], "schema"
            for name in [None, *inside]:
                if name:
                    holder, key = holder[key]["properties"], name
                holder[key] = copy.deepcopy(resolved(holder[key]))
                if "items" in holder[key]:
                    holder, key = holder[key], "items"
                    holder[key] = copy.deepcopy(resolved(holder[key]))
            return holder[key]["properties"]


exec(sys.argv[2], {**names, "body": body, "answer": answer})
for name, file in files.items():
    file.write_text(yaml.safe_dump(names[name]))
(spec / "error_codes.txt").write_text("\n".join(names["codes"]))
PY
  seven_times "$change" "$@"
}
# breaks <sed> <file in each SDK>... -- <line>: changes the sources, and puts them back.
breaks() {
  local change=$1 files=()
  shift
  while [ "$1" != -- ]; do files+=("$tmp/contract/$1"); shift; done
  shift
  sed -i -E "$change" "${files[@]}"
  seven_times "$change" "$@"
  sources
}
sync=/accounts/{accountId}/transactions/sync
sources
rm -rf "$tmp/contract/spec"
cp -r "$root/spec" "$tmp/contract/"
"$python" "$tmp/contract/bin/check_parity.py" >/dev/null || { echo 'parity fails without a change' >&2; exit 1; }

# A parameter with another name, one that is read elsewhere, one that only the manifest has.
differs 'next(p for p in v2["paths"]["/transactions/search"]["get"]["parameters"] if p.get("name") == "tesote_account_id")["name"] = "renamed"' \
  'GET /v2/transactions/search: the API has no parameter tesote_account_id' \
  'GET /v2/transactions/search: the parameter renamed cannot be sent'
differs 'body("/transactions/sync").pop("cursor"); v2["paths"]["/transactions/sync"]["post"]["parameters"] = [{"name": "cursor", "in": "query"}]' \
  'POST /v2/transactions/sync: the API reads cursor from the query'
differs 'parity["contract"]["undocumented"]["GET /v2/accounts"].append("other")' \
  'GET /v2/accounts: the parameter other cannot be sent'
# A field that one route of two has lost, and one that an answer must have.
for route in "$sync" /transactions/sync; do
  differs "answer('$route')['renamed'] = answer('$route').pop('cursor_used')" \
    "[A-Za-z]+\\.cursor_used: POST /v2${route/accountId/account_id} has no such field" \
    "[A-Za-z]+: the field renamed of POST /v2${route/accountId/account_id} is dropped"
done
differs 'answer("/transactions/search", "get").pop("pagination")' \
  'GET /v2/transactions/search: the answer has no pagination.total_count'
# A field that only the entries of one list have got, and one beside the object an answer is for.
for version in v1 v2; do
  differs "answer('/accounts', 'get', '$version', 'accounts')['added'] = {'type': 'string'}" \
    "Account: the field added of GET /$version/accounts accounts is dropped"
done
differs 'answer("/accounts/{accountId}", "get")["added"] = {"type": "string"}' \
  'GET /v2/accounts/[{][}]: the field added of the answer is dropped'
# A list that is an object now, and an object that no model is compared with.
differs 'answer("/transactions/search", "get")["transactions"] = {"type": "object", "properties": {"id": {}}}' \
  'GET /v2/transactions/search: transactions[[][]]: the answer has transactions[{][}]'
differs 'answer("/accounts", "get", "v2", "accounts", "bank")["country"] = {"type": "object", "properties": {"code": {}}}' \
  'GET /v2/accounts accounts bank country: under no model in spec/parity.yaml'
# An operation with another path; an error code with another name, another class, no entry.
differs 'v2["paths"]["/transactions/renamed"] = v2["paths"].pop("/transactions/bulk")' \
  'POST /v2/transactions/bulk: the API has no such operation' \
  'POST /v2/transactions/renamed: not in .*/[Oo_a-z]+\.[a-z]+'
differs 'codes[codes.index("QUERY_TIMEOUT")] = "RENAMED"' 'RENAMED: no error for this code'
differs 'next(e for e in parity["errors"] if e["code"] == "QUERY_TIMEOUT")["class"] = "ServiceUnavailableError"' \
  'QUERY_TIMEOUT: raises QueryTimeout[A-Za-z]+, not ServiceUnavailableError'

rm -rf "$tmp/contract/spec"
cp -r "$root/spec" "$tmp/contract/"
java=packages/java/src/main/java/com/tesote/sdk
errors=(packages/ts/src/errors.ts packages/python/src/tesote_sdk/errors.py packages/ruby/lib/tesote_sdk/errors.rb
  "$java/errors/ErrorDispatcher.java" packages/php/src/Errors/ApiException.php go/errors_map.go
  packages/csharp/src/Errors/ErrorDispatcher.cs)
# The entry of the code is gone; the retry rule still names it.
breaks 's/QUERY_TIMEOUT/OTHER/' "${errors[@]}" -- 'QUERY_TIMEOUT: no error for this code'
resources=(packages/ts/src/v2/accounts.ts packages/python/src/tesote_sdk/v2/accounts.py
  packages/ruby/lib/tesote_sdk/v2/accounts.rb "$java/v2/AccountsClient.java" packages/php/src/V2/Accounts.php
  go/v2/accounts.go packages/csharp/src/V2/AccountsClient.cs)
# A path written outside the table, and a request that goes around it.
breaks '$a x("/status")' "${resources[@]}" -- '/status: called, and not in .*'
breaks '$a transport.request(client.Do(x))' "${resources[@]}" -- '.*ccounts.*: a request that does not go through .*'
# The table still has the name, and nothing sends it any more: the options test of the SDK fails.
if [ -n "$go" ]; then
  export GOCACHE=$gocache
  (cd "$tmp/contract/go" && "$go" test -count=1 -run EveryOption ./v2 >/dev/null) ||
    { echo 'the options test fails without a change' >&2; exit 1; }
  sed -i '/p.Text("external_service_id"/d' "$tmp/contract/go/v2/transactions.go"
  if (cd "$tmp/contract/go" && "$go" test -count=1 -run EveryOption ./v2 >/dev/null); then
    echo 'the options test passed without external_service_id' >&2
    exit 1
  fi
else
  echo 'no Go here: the options test was not tried on a lost parameter' >&2
fi
