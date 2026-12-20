#!/usr/bin/env bash
# Test runner for install.sh. Pure bash; works on macOS /bin/bash 3.2. Beyond bash the suite needs
# only the stock `shasum`, `unzip` and `zip` (the last builds the engine fixture) and, for one case,
# `node` (it runs the plugin's logic module to compare the shipped engine pins with it).
# Usage: bash tests/run.sh [name-filter]   (from the plugin's folder; any other cwd works too)
# Prints one line per test; exits non-zero if any test fails (the temp dir of a failed test is kept).
set -u

TESTS_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# The caller's node, located before the toolset is pinned: the pins case runs the logic module
# with it (lib.sh: logic_engine_record). A suite without node names the need in that case.
NODE_BIN=$(command -v node 2> /dev/null || true)
# A fixed toolset: no real herdr-app, the system bash/sed/grep/awk.
export PATH="/usr/bin:/bin:/usr/sbin:/sbin"
. "$TESTS_DIR/lib.sh" || exit 2
for f in "$TESTS_DIR"/cases/*.sh; do
  # shellcheck disable=SC1090  # the case list is a glob by design, not a constant path
  . "$f" || { echo "tests: cannot load $f (syntax error?)" >&2; exit 2; }
done

FILTER="${1:-}"
passed=0
failed=0
failed_tests=""

run_test() {
  local name="$1" tmp rc
  tmp=$(mktemp -d "${TMPDIR:-/tmp}/herdr-plantuml-preview-test.XXXXXX") || exit 2
  TEST_ROOT="$tmp"
  TEST_HOME="$tmp/home"
  mkdir -p "$TEST_HOME" "$tmp/bin"
  # The stubs are first on PATH for every test: herdr-app (the Herdr CLI double), curl (a fixture
  # copier that never touches the network) and uname (a passthrough a test can pin to any platform).
  cp "$TESTS_DIR/stub/herdr-app" "$tmp/bin/herdr-app" && chmod +x "$tmp/bin/herdr-app"
  cp "$TESTS_DIR/stub/curl" "$tmp/bin/curl" && chmod +x "$tmp/bin/curl"
  cp "$TESTS_DIR/stub/uname" "$tmp/bin/uname" && chmod +x "$tmp/bin/uname"
  export PATH="$tmp/bin:$PATH"
  export HERDR_APP_HOME="$TEST_HOME"
  (cd "$tmp" && "$name")
  rc=$?
  if [ "$rc" -eq 0 ]; then
    echo "ok   $name"
    passed=$((passed + 1))
    rm -rf "$tmp"
  else
    echo "FAIL $name (exit $rc; kept $tmp)"
    failed=$((failed + 1))
    failed_tests="$failed_tests $name"
  fi
}

for name in $(declare -F | awk '{print $3}' | grep '^test_'); do
  if [ -n "$FILTER" ]; then
    case "$name" in *"$FILTER"*) ;; *) continue ;; esac
  fi
  run_test "$name"
done

echo "$passed passed, $failed failed"
[ "$failed" -eq 0 ] || { echo "failed:$failed_tests" >&2; exit 1; }
