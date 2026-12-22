# Shared helpers for the install.sh tests of link-to-editor. Sourced by tests/run.sh; pure bash
# (macOS /bin/bash 3.2 compatible). Grown from branch-switch/tests/lib.sh.
#
# Every test gets a fresh temporary Herdr home ($HERDR_APP_HOME) and a `herdr-app` stub first in
# PATH (tests/stub/herdr-app). Tests assert only what the script's command line exposes: exit code,
# stdout/stderr, the resulting file tree, the stub's log. Never the script's internals.

# The plugin's folder (install.sh, herdr-plugin.toml, mods/): the tests sit in its tests/ and may
# be run from anywhere.
PLUGIN_DIR=$(cd "$TESTS_DIR/.." && pwd)
FIXTURES="$TESTS_DIR/fixtures"
SCRIPT="$PLUGIN_DIR/install.sh"

MOD_ID=link-to-editor
# Exactly the files an install puts into mods/link-to-editor (the acceptance criterion's list).
MOD_FILES="mod.json link.js main.js logic.js presets.js"
# The order-hint fixture both suites read: logic/orderhint.test.mjs pins orderHint()'s return for
# every case, and the cases here assert the installer prints the same sentence (ticket #35).
ORDER_FIXTURE="$FIXTURES/order-hint.tsv"
# The first words of any printed hint sentence: what "nothing is printed" assertions look for.
HINT_MARKER='link_handlers puts '
# The line the installer tells the person to paste to their agent (ticket #35, verbatim).
PASTE_LINE='Read ~/.config/herdr-app/AGENTS.md, then in my layout put link-to-editor first in link_handlers'
# The words of the shipped-layout note (a layout Herdr ships, no personal copy of it).
SHIPPED_MARKER='Herdr adds link-to-editor'

fail() { printf 'not ok: %s\n' "$*" >&2; exit 1; }

mod_dir() { printf '%s\n' "$HERDR_APP_HOME/mods/link-to-editor"; }

# new_home: an empty Herdr home (mods/ and layouts/ exist, nothing installed). Herdr's own mods
# have no link rules and its stock layout has no root link_handlers: the scan starts from silence.
new_home() {
  mkdir -p "$HERDR_APP_HOME/mods" "$HERDR_APP_HOME/layouts"
}

# run_install [args...]: run the script under test; result in STATUS, OUT, ERR. The stub's call
# counters start at zero, so its "nth call" injections (STUB_FAIL_CHECK) count this run.
run_install() {
  OUT="$TEST_ROOT/stdout"; ERR="$TEST_ROOT/stderr"
  rm -f "$HERDR_APP_HOME"/.stub-count-* 2>/dev/null
  bash "$SCRIPT" "$@" >"$OUT" 2>"$ERR"
  STATUS=$?
}

assert_status() { [ "$STATUS" -eq "$1" ] || fail "expected exit code $1, got $STATUS"; }
assert_nonzero() { [ "$STATUS" -ne 0 ] || fail "expected a non-zero exit code, got 0"; }

# assert_out TEXT: stdout+stderr mention TEXT (case-insensitive, fixed string).
assert_out() { cat "$OUT" "$ERR" | grep -qiF -- "$1" || fail "expected the output to mention: $1"; }
assert_no_out() { ! cat "$OUT" "$ERR" | grep -qiF -- "$1" || fail "expected the output NOT to mention: $1"; }
assert_stdout() { grep -qiF -- "$1" "$OUT" || fail "expected stdout to mention: $1"; }
assert_no_stdout() { ! grep -qiF -- "$1" "$OUT" || fail "expected stdout NOT to mention: $1"; }

# assert_sentence SENTENCE: stdout carries SENTENCE as a whole line, letter for letter — the
# fixture's wording, case-sensitively (the hint's wording is the one orderHint() returns).
assert_sentence() { grep -qxF -- "$1" "$OUT" || fail "expected stdout to carry the exact line: $1"; }
assert_no_sentence() { ! grep -qxF -- "$1" "$OUT" || fail "expected stdout NOT to carry the exact line: $1"; }

assert_exists() { [ -e "$1" ] || fail "expected to exist: $1"; }
assert_missing() { [ ! -e "$1" ] || fail "expected not to exist: $1"; }

# assert_same_file A B: same bytes.
assert_same_file() { cmp -s "$1" "$2" || fail "expected $1 to be byte-identical to $2"; }

# assert_stub_calls TEXT N: the stub's log has N lines containing TEXT.
assert_stub_calls() {
  local n
  n=$(stub_log | grep -cF -- "$1") || true
  [ "$n" -eq "$2" ] || fail "expected $2 herdr-app call(s) with '$1', found $n:$(stub_log | sed 's/^/\\n  /')"
}

stub_log() { cat "$HERDR_APP_HOME/.stub-log" 2>/dev/null; }

# assert_no_leftover_temp_files: no temporary or set-aside file of the script is left in the Herdr
# home, whether the run succeeded, failed, or was rolled back (hidden names Herdr ignores).
assert_no_leftover_temp_files() {
  local found
  found=$(find "$HERDR_APP_HOME" \( -name '.*tmp*' -o -name '.*old*' \) 2>/dev/null | grep -v '/\.stub-')
  [ -z "$found" ] || fail "expected no temporary file left in the Herdr home, found: $found"
}

# --- Seeding the home ---------------------------------------------------------------------------

# seed_mod NAME [with|without]: a mod folder whose mod.json declares a file link rule (with) or
# only a URL rule (without) — the two sides of the installer's file-rules check, which must agree
# with link.js's hasFileRules (a URL-only mod never competes for file links).
seed_mod() {
  local name="$1" rules="${2:-with}"
  mkdir -p "$HERDR_APP_HOME/mods/$name"
  case "$rules" in
    with)
      printf '{ "place": "none", "link_handlers": [{ "kind": "file", "pattern": "." }] }\n' \
        > "$HERDR_APP_HOME/mods/$name/mod.json" ;;
    without)
      printf '{ "place": "none", "link_handlers": [{ "kind": "url", "pattern": "." }] }\n' \
        > "$HERDR_APP_HOME/mods/$name/mod.json" ;;
    *) fail "seed_mod: unknown rules '$rules' (with or without)" ;;
  esac
}

# write_layout NAME HANDLERS_JSON [CLONED_FROM]: a layout file as Herdr writes them
# (pretty-printed), with the given root link_handlers as JSON text ('["a", "b"]', or "" for a
# layout without the field) and, when CLONED_FROM is given, a cloned_from recording it — the mark
# of a personal copy; a layout without one is what Herdr ships.
write_layout() {
  local name="$1" handlers="$2" clone="${3:-}" cloned=""
  local file="$HERDR_APP_HOME/layouts/$name.json"
  if [ -n "$clone" ]; then
    cloned=$(printf '  "cloned_from": { "name": "%s", "version": "0.1.21" },\n' "$clone")
  fi
  {
    printf '{\n'
    printf '%s' "$cloned"
    printf '  "id": "root",\n'
    printf '  "type": "row",\n'
    if [ -n "$handlers" ]; then
      printf '  "link_handlers": %s,\n' "$handlers"
    fi
    printf '  "children": []\n'
    printf '}\n'
  } > "$file"
}

# layout_file NAME: the path of layout NAME.
layout_file() { printf '%s\n' "$HERDR_APP_HOME/layouts/$1.json"; }

# --- Reading the shared fixture ------------------------------------------------------------------

# fixture_lines: the fixture's case lines (comments and blanks stripped).
fixture_lines() {
  local line
  while IFS= read -r line; do
    case "$line" in '' | '#'*) continue ;; esac
    printf '%s\n' "$line"
  done < "$ORDER_FIXTURE"
}

# fixture_names LINE: the case's names (everything before the last tab — the sentence is last),
# one per line.
fixture_names() {
  local rest="${1%$'\t'*}" name
  while [ -n "$rest" ]; do
    case "$rest" in
      *$'\t'*) name=${rest%%$'\t'*}; rest=${rest#*$'\t'} ;;
      *) name=$rest; rest="" ;;
    esac
    printf '%s\n' "$name"
  done
}

# fixture_sentence LINE: the case line's sentence (after the last tab); "-" means null.
fixture_sentence() { printf '%s\n' "${1##*$'\t'}"; }

# hint_sentence: the fixture's sentence for the layout every hint test builds — editor-links ahead
# of link-to-editor, one competitor. The four cases that assert it (modes.sh, parse.sh twice,
# shipped.sh) looked the line up with the same grep; it lives here now, once.
hint_sentence() {
  fixture_sentence "$(grep -F $'editor-links\tlink-to-editor' "$ORDER_FIXTURE" | head -n 1)"
}

# join_commas: the non-empty lines on stdin joined with ", " into JOINED — the one ", "-join the
# fixture builders share. Called with stdin redirected from a process substitution, never down a
# pipe: a pipeline segment runs in a subshell and JOINED would not survive it (set -u).
join_commas() {
  JOINED=""
  local name
  while IFS= read -r name; do
    [ -n "$name" ] || continue
    if [ -z "$JOINED" ]; then JOINED="$name"; else JOINED="$JOINED, $name"; fi
  done
}

# fixture_names_as_input LINE: the case's names joined ", " (for failure messages).
fixture_names_as_input() {
  join_commas < <(fixture_names "$1")
  printf '%s\n' "$JOINED"
}

# fixture_case_names LINE: the case line's names as a JSON array literal, for write_layout.
fixture_case_names() {
  join_commas < <(fixture_names "$1" | sed 's/.*/"&"/')
  printf '[%s]' "$JOINED"
}

# seed_fixture_mods LINE: a mod with a file rule for every case name that is not the plugin's own
# (the plugin's mod arrives with the install under test).
seed_fixture_mods() {
  local name
  while IFS= read -r name; do
    [ -n "$name" ] || continue
    [ "$name" = "$MOD_ID" ] && continue
    seed_mod "$name" with
  done < <(fixture_names "$1")
}
