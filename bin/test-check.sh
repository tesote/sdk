#!/usr/bin/env bash
# Exercise the scripts in an isolated fake checkout without installing toolchains, and
# pin what the Composer archive ships.
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
python=$(command -v python3)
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

# A name that the API description does not have fails in every SDK, and so does one that an
# SDK leaves out: the description is changed here, so all seven are wrong at once.
mkdir -p "$tmp/contract/bin"
cp "$root/bin/check_parity.py" "$root/bin/contract.py" "$tmp/contract/bin/"
ln -s "$root/packages" "$root/go" "$tmp/contract/"
differs() {
  local change=$1 line report
  shift
  rm -rf "$tmp/contract/spec"
  cp -r "$root/spec" "$tmp/contract/"
  sed -i "$change" "$tmp/contract/spec/v2.openapi.yaml" "$tmp/contract/spec/error_codes.txt"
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
differs 's/name: tesote_account_id$/name: renamed/' \
  'GET /v2/transactions/search: the API has no parameter tesote_account_id' \
  'GET /v2/transactions/search: the parameter renamed cannot be sent'
differs 's/^\( *\)cursor_used:$/\1renamed:/' \
  '[A-Za-z]+\.cursor_used: POST /v2/accounts/\{account_id\}/transactions/sync has no such field' \
  '[A-Za-z]+: the field renamed of POST /v2/accounts/\{account_id\}/transactions/sync is dropped'
differs 's|^  /transactions/bulk:$|  /transactions/renamed:|' \
  'POST /v2/transactions/bulk: the API has no such operation' \
  'POST /v2/transactions/renamed: not in .*'
differs 's/^QUERY_TIMEOUT$/RENAMED/' 'RENAMED: no error for this code'
