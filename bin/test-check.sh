#!/usr/bin/env bash
# Exercise the scripts in an isolated fake checkout without installing toolchains, and
# pin what the Composer archive ships.
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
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
if FAIL_MATCH='npm test' ./bin/check packages/ts/src/client.ts; then
  echo 'narrow gate failure not propagated' >&2
  exit 1
fi

archived=$(git -C "$root" archive --worktree-attributes HEAD | tar t)
grep -qx 'packages/php/src/Transport.php' <<< "$archived" || { echo 'Composer archive lacks the PHP source' >&2; exit 1; }
if stray=$(grep -vE '^(composer\.json|LICENSE|README\.md|packages/|packages/php/(src/.*|\.gitignore|CHANGELOG\.md|LICENSE|README\.md|VERSION)?)$' <<< "$archived"); then
  printf 'Composer archive ships files it should not; see .gitattributes:\n%s\n' "$stray" >&2
  exit 1
fi
