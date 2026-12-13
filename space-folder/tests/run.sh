#!/usr/bin/env bash
# Test runner for install.sh (the installer seam: the script's command line against the herdr-app stub).
# Pure bash, no dependencies; works on macOS /bin/bash 3.2.
# Usage: bash tests/run.sh [name-filter]   (from the plugin's folder; any other cwd works too)
# Prints one line per test; exits non-zero if any test fails (the temp dir of a failed test is kept).
# The decision-logic tests are the other seam and have their own runner: tests/logic/run.sh (node --test).
set -u

TESTS_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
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
  tmp=$(mktemp -d "${TMPDIR:-/tmp}/herdr-space-folder-test.XXXXXX") || exit 2
  TEST_ROOT="$tmp"
  TEST_HOME="$tmp/home"
  mkdir -p "$TEST_HOME" "$tmp/bin"
  cp "$TESTS_DIR/stub/herdr-app" "$tmp/bin/herdr-app" && chmod +x "$tmp/bin/herdr-app"
  # The script waits a second for Herdr to react to a keys.json it just wrote (the error file next
  # to it); the stub reacts at once, so the wait is a no-op here.
  printf '#!/bin/sh\nexit 0\n' > "$tmp/bin/sleep" && chmod +x "$tmp/bin/sleep"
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
