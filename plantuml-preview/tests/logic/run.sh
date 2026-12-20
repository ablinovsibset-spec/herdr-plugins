#!/usr/bin/env bash
# Runs the plantuml-preview logic tests (the built-in `node --test`, no dependencies) from any directory.
# Usage: bash tests/logic/run.sh        (needs Node 22 or newer on PATH)
#
# The glob is quoted on purpose: Node 23+ takes files or globs as test targets, not folders,
# so `node --test tests/logic/` no longer works there. The same two commands by hand:
#   node --test 'plantuml-preview/tests/logic/*.test.mjs'   (from the repo root)
#   node --test 'tests/logic/*.test.mjs'                    (from the plugin folder)
cd "$(dirname "$0")/../.." && exec node --test 'tests/logic/*.test.mjs'
