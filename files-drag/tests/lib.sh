# Shared helpers for the install.sh tests. Sourced by tests/run.sh; pure bash (macOS /bin/bash 3.2 compatible).
#
# Every test gets a fresh temporary Herdr home ($HERDR_APP_HOME) seeded from tests/fixtures and a
# `herdr-app` stub first in PATH (tests/stub/herdr-app). Tests assert only what the script's command
# line exposes: exit code, stdout/stderr, the resulting file tree and the stub's observable state.

# The plugin's folder (install.sh, herdr-plugin.toml): the tests sit in its tests/ and may be run from anywhere.
PLUGIN_DIR=$(cd "$TESTS_DIR/.." && pwd)
FIXTURES="$TESTS_DIR/fixtures"
SCRIPT="$PLUGIN_DIR/install.sh"

# Anchor lines of the stock Files mod / main layout (see tests/fixtures).
MOD_ANCHOR='.on_click((_e, cx) => entry.dir ? this.toggle(path, cx) : this.show(path, cx))'
LAYOUT_ANCHOR='"mod": "files"'

fail() { printf 'not ok: %s\n' "$*" >&2; exit 1; }

# new_home: a stock Herdr home with the Files mod and the main layout, a "running window", layout main shown.
new_home() {
  mkdir -p "$HERDR_APP_HOME/mods/files" "$HERDR_APP_HOME/layouts"
  cp "$FIXTURES/mod-main.js" "$HERDR_APP_HOME/mods/files/main.js"
  cp "$FIXTURES/mod.json" "$HERDR_APP_HOME/mods/files/mod.json"
  cp "$FIXTURES/layout-main.json" "$HERDR_APP_HOME/layouts/main.json"
  touch "$HERDR_APP_HOME/herdr-app.sock"
  stub_show main
}

# run_install [args...]: run the script under test; result in STATUS, OUT, ERR.
run_install() {
  OUT="$TEST_ROOT/stdout"; ERR="$TEST_ROOT/stderr"
  bash "$SCRIPT" "$@" >"$OUT" 2>"$ERR"
  STATUS=$?
}

assert_status() { [ "$STATUS" -eq "$1" ] || fail "expected exit code $1, got $STATUS"; }
assert_nonzero() { [ "$STATUS" -ne 0 ] || fail "expected a non-zero exit code, got 0"; }

# assert_out TEXT: stdout+stderr mention TEXT (case-insensitive, fixed string).
assert_out() { cat "$OUT" "$ERR" | grep -qiF -- "$1" || fail "expected the output to mention: $1"; }
assert_no_out() { ! cat "$OUT" "$ERR" | grep -qiF -- "$1" || fail "expected the output NOT to mention: $1"; }
assert_stdout() { grep -qiF -- "$1" "$OUT" || fail "expected stdout to mention: $1"; }

assert_exists() { [ -e "$1" ] || fail "expected to exist: $1"; }
assert_missing() { [ ! -e "$1" ] || fail "expected not to exist: $1"; }

# assert_line_count FILE TEXT N: TEXT occurs on exactly N lines of FILE.
assert_line_count() {
  local n
  n=$(grep -cF -- "$2" "$1") || true
  [ "$n" -eq "$3" ] || fail "expected '$2' on $3 line(s) of $1, found $n"
}

# snapshot: checksums of everything in the Herdr home that a user owns (mods, layouts, notes, stash).
snapshot() {
  (cd "$HERDR_APP_HOME" && find mods layouts mods-old AGENTS.local.md -type f 2>/dev/null | LC_ALL=C sort \
     | while IFS= read -r f; do cksum "$f"; done)
}

# The stub keeps the shown layout in $HERDR_APP_HOME/.stub-state.
stub_show() { printf 'layout=%s\n' "$1" > "$HERDR_APP_HOME/.stub-state"; }
shown_layout() { sed -n 's/^layout=//p' "$HERDR_APP_HOME/.stub-state" 2>/dev/null; }
assert_shown() { [ "$(shown_layout)" = "$1" ] || fail "expected layout '$1' to be shown, got '$(shown_layout)'"; }

# assert_patched_mod: the clone's main.js turns every tree row into a drag source, exactly once, right after the click handler.
assert_patched_mod() {
  local file="$HERDR_APP_HOME/mods/my-files/main.js" anchor_line next_line
  assert_exists "$file"
  assert_line_count "$file" "$MOD_ANCHOR" 1
  assert_line_count "$file" '.drag_paths(' 1
  anchor_line=$(grep -nF -- "$MOD_ANCHOR" "$file" | cut -d: -f1)
  next_line=$(sed -n "$((anchor_line + 1))p" "$file")
  case "$next_line" in
    *'.drag_paths('*'${this.root}/${path}'*'this.on'*) ;;
    *) fail "expected the drag source right after the click handler, got: $next_line" ;;
  esac
}

# assert_patched_layout: the layout clone points the Files block at my-files and keeps the block's own id.
assert_patched_layout() {
  local file="$HERDR_APP_HOME/layouts/my-layout.json"
  assert_exists "$file"
  assert_line_count "$file" '"mod": "my-files"' 1
  assert_line_count "$file" '"mod": "files"' 0
  assert_line_count "$file" '"id": "files"' 1
  assert_line_count "$file" '"active": "files"' 1
}

assert_note_once() {
  local file="$HERDR_APP_HOME/AGENTS.local.md"
  assert_exists "$file"
  assert_line_count "$file" '<!-- files-drag start -->' 1
  assert_line_count "$file" '<!-- files-drag end -->' 1
}

# stock_mod_learns_to_drag: simulate a Herdr update whose stock Files mod already has the drag source.
stock_mod_learns_to_drag() {
  local stock="$HERDR_APP_HOME/mods/files/main.js" line
  line=$(grep -nF -- "$MOD_ANCHOR" "$stock" | cut -d: -f1)
  { sed -n "1,${line}p" "$stock"
    printf '        .drag_paths([`${this.root}/${path}`], { on: this.on })\n'
    sed -n "$((line + 1)),\$p" "$stock"; } > "$TEST_ROOT/stock.js"
  mv "$TEST_ROOT/stock.js" "$stock"
  assert_line_count "$stock" '.drag_paths(' 1
}

# stash_path: prints the path of the single mods-old/my-files.old-<non-empty suffix> entry (fails otherwise).
stash_path() {
  local found
  found=$(ls -d "$HERDR_APP_HOME"/mods-old/my-files.old-* 2>/dev/null)
  [ "$(printf '%s\n' "$found" | grep -c .)" -eq 1 ] || fail "expected exactly one stashed clone mods-old/my-files.old-<time>, got: ${found:-none}"
  [ "$(basename "$found")" != "my-files.old-" ] || fail "expected a timestamp after my-files.old-"
  printf '%s\n' "$found"
}

# assert_nothing_stashed: no clone is left under mods-old/ (the folder may be missing or empty).
assert_nothing_stashed() {
  local found
  found=$(ls -A "$HERDR_APP_HOME/mods-old" 2>/dev/null)
  [ -z "$found" ] || fail "expected nothing stashed under mods-old/, found: $found"
}
