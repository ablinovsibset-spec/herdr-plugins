# Shared helpers for the install.sh tests of branch-switch (grown from files-drag/tests/lib.sh). Sourced by
# tests/run.sh; pure bash (macOS /bin/bash 3.2 compatible).
#
# Every test gets a fresh temporary Herdr home ($HERDR_APP_HOME) seeded from tests/fixtures and a
# `herdr-app` stub first in PATH (tests/stub/herdr-app). Tests assert only what the script's command
# line exposes: exit code, stdout/stderr, the resulting file tree, the stub's log, the contents of
# keys.json and AGENTS.local.md. Never the script's internals.

# The plugin's folder (install.sh, herdr-plugin.toml, mods/, reference/): the tests sit in its tests/
# and may be run from anywhere.
PLUGIN_DIR=$(cd "$TESTS_DIR/.." && pwd)
FIXTURES="$TESTS_DIR/fixtures"
SCRIPT="$PLUGIN_DIR/install.sh"

# The whole-line anchors of the stock workspace-status mod and the layout anchor (see tests/fixtures).
MOD_ANCHOR_IMPORT='import { spaces, agents, theme, run, window, keys } from "herdr";'
MOD_ANCHOR_RENDER='  render() {'
MOD_ANCHOR_LABEL='      .when(Boolean(space?.branch), el => el.child(label("branch", space.branch)))'
MOD_EDIT_LABEL='      .children(this.branchLabel.render(space, label, t))'
LAYOUT_ANCHOR='"mod": "workspace-status"'
LAYOUT_REPLACEMENT='"mod": "my-workspace-status"'
KEYS_ENTRY='"cmd-shift-g": "mod.open:branches"'
NOTE_START='<!-- branch-switch start -->'
NOTE_END='<!-- branch-switch end -->'

fail() { printf 'not ok: %s\n' "$*" >&2; exit 1; }

clone_dir() { printf '%s\n' "$HERDR_APP_HOME/mods/my-workspace-status"; }
branches_dir() { printf '%s\n' "$HERDR_APP_HOME/mods/branches"; }
layout_file() { printf '%s\n' "$HERDR_APP_HOME/layouts/my-layout.json"; }
keys_file() { printf '%s\n' "$HERDR_APP_HOME/keys.json"; }
notes_file() { printf '%s\n' "$HERDR_APP_HOME/AGENTS.local.md"; }

# new_home: a stock Herdr home with the workspace-status mod, the main layout and keys.json, a "running
# window", layout main shown.
new_home() {
  mkdir -p "$HERDR_APP_HOME/mods/workspace-status" "$HERDR_APP_HOME/layouts"
  cp "$FIXTURES/workspace-status-main.js" "$HERDR_APP_HOME/mods/workspace-status/main.js"
  cp "$FIXTURES/workspace-status-mod.json" "$HERDR_APP_HOME/mods/workspace-status/mod.json"
  cp "$FIXTURES/layout-main.json" "$HERDR_APP_HOME/layouts/main.json"
  cp "$FIXTURES/keys.json" "$HERDR_APP_HOME/keys.json"
  touch "$HERDR_APP_HOME/herdr-app.sock"
  stub_show main
}

# run_install [args...]: run the script under test; result in STATUS, OUT, ERR. The stub's call counters
# start at zero, so its "nth call" injections (STUB_FAIL_STATUS_AT, STUB_SIGNAL_AT) count this run.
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

assert_exists() { [ -e "$1" ] || fail "expected to exist: $1"; }
assert_missing() { [ ! -e "$1" ] || fail "expected not to exist: $1"; }

# assert_same_file A B: same bytes.
assert_same_file() { cmp -s "$1" "$2" || fail "expected $1 to be byte-identical to $2"; }
# assert_same_text A B: same text up to trailing newlines (for a file whose last line has no newline).
assert_same_text() { [ "$(cat "$1")" = "$(cat "$2")" ] || fail "expected the text of $1 to equal $2"; }

# assert_line_count FILE TEXT N: TEXT occurs on exactly N lines of FILE.
assert_line_count() {
  local n
  n=$(grep -cF -- "$2" "$1") || true
  [ "$n" -eq "$3" ] || fail "expected '$2' on $3 line(s) of $1, found $n"
}

# assert_whole_line_count FILE LINE N: exactly N lines of FILE are LINE.
assert_whole_line_count() {
  local n
  n=$(grep -xFc -- "$2" "$1") || true
  [ "$n" -eq "$3" ] || fail "expected the whole line '$2' on $3 line(s) of $1, found $n"
}

# snapshot: checksums of everything in the Herdr home that a user owns (mods, layouts, stash, keys, notes).
snapshot() {
  (cd "$HERDR_APP_HOME" && find mods layouts mods-old keys.json AGENTS.local.md -type f 2>/dev/null | LC_ALL=C sort \
     | while IFS= read -r f; do cksum "$f"; done)
}

# --- The stub's state ---------------------------------------------------------------------------

# The stub keeps the shown layout in $HERDR_APP_HOME/.stub-state.
stub_show() { printf 'layout=%s\n' "$1" > "$HERDR_APP_HOME/.stub-state"; }
shown_layout() { sed -n 's/^layout=//p' "$HERDR_APP_HOME/.stub-state" 2>/dev/null; }
assert_shown() { [ "$(shown_layout)" = "$1" ] || fail "expected layout '$1' to be shown, got '$(shown_layout)'"; }

stub_log() { cat "$HERDR_APP_HOME/.stub-log" 2>/dev/null; }
stub_log_clear() { : > "$HERDR_APP_HOME/.stub-log"; }
# assert_stub_calls TEXT N: the stub's log has N lines containing TEXT.
assert_stub_calls() {
  local n
  n=$(stub_log | grep -cF -- "$1") || true
  [ "$n" -eq "$2" ] || fail "expected $2 herdr-app call(s) with '$1', found $n:$(stub_log | sed 's/^/\\n  /')"
}

# --- The installed tree -------------------------------------------------------------------------

# assert_patched_clone: the clone's main.js is the plugin's edit of the stock mod, byte for byte.
assert_patched_clone() {
  local file
  file="$(clone_dir)/main.js"
  assert_exists "$file"
  assert_same_file "$file" "$PLUGIN_DIR/reference/my-workspace-status.main.js"
  assert_whole_line_count "$file" "$MOD_ANCHOR_LABEL" 0
  assert_whole_line_count "$file" "$MOD_EDIT_LABEL" 1
}

# assert_clone_helpers: the helper, the two shared modules and the fetch button's icon are in the
# clone, as the plugin ships them.
assert_clone_helpers() {
  local d
  d=$(clone_dir)
  assert_same_file "$d/branch-label.js" "$PLUGIN_DIR/mods/my-workspace-status/branch-label.js"
  assert_same_file "$d/logic.js" "$PLUGIN_DIR/mods/branches/logic.js"
  assert_same_file "$d/repo.js" "$PLUGIN_DIR/mods/branches/repo.js"
  assert_same_file "$d/branch-sync.svg" "$PLUGIN_DIR/mods/my-workspace-status/branch-sync.svg"
}

# assert_branches_mod: the branches mod's own four files are the plugin's.
assert_branches_mod() {
  local f
  for f in mod.json main.js logic.js repo.js; do
    assert_same_file "$(branches_dir)/$f" "$PLUGIN_DIR/mods/branches/$f"
  done
}

# assert_patched_layout: the layout clone points the status block at the clone and keeps the block's id.
assert_patched_layout() {
  local file
  file=$(layout_file)
  assert_exists "$file"
  assert_line_count "$file" "$LAYOUT_REPLACEMENT" 1
  assert_line_count "$file" "$LAYOUT_ANCHOR" 0
  assert_line_count "$file" '"id": "status"' 1
}

# assert_stock_untouched: the stock mod, layout and keys are as shipped.
assert_stock_untouched() {
  assert_same_file "$FIXTURES/workspace-status-main.js" "$HERDR_APP_HOME/mods/workspace-status/main.js"
  assert_same_file "$FIXTURES/workspace-status-mod.json" "$HERDR_APP_HOME/mods/workspace-status/mod.json"
  assert_same_file "$FIXTURES/layout-main.json" "$HERDR_APP_HOME/layouts/main.json"
}

# assert_json_balanced FILE: braces and brackets pair up (the tests have no JSON parser).
assert_json_balanced() {
  local o c
  o=$(tr -cd '{' < "$1" | wc -c | tr -d ' '); c=$(tr -cd '}' < "$1" | wc -c | tr -d ' ')
  [ "$o" = "$c" ] || fail "expected balanced braces in $1, found $o opening and $c closing"
  o=$(tr -cd '[' < "$1" | wc -c | tr -d ' '); c=$(tr -cd ']' < "$1" | wc -c | tr -d ' ')
  [ "$o" = "$c" ] || fail "expected balanced brackets in $1, found $o opening and $c closing"
}

# assert_keys_binding: keys.json has the hotkey as the last entry of "global", the rest as it was, and
# Herdr did not reject the file.
assert_keys_binding() {
  local file n next before
  file=$(keys_file)
  assert_exists "$file"
  assert_line_count "$file" "$KEYS_ENTRY" 1
  n=$(grep -nF -- "$KEYS_ENTRY" "$file" | cut -d: -f1)
  next=$(sed -n "$((n + 1))p" "$file")
  case "$next" in
    '  },' | '  }') ;;
    *) fail "expected the binding to be the last entry of global (the next line closes the section), got: $next" ;;
  esac
  before=$(sed -n "$((n - 1))p" "$file")
  case "$before" in
    *,) ;;
    *) fail "expected the entry before the binding to end with a comma, got: $before" ;;
  esac
  # Without the binding (and the comma it made the previous entry need) the file is the original.
  grep -vF -- "$KEYS_ENTRY" "$file" | sed "$((n - 1))s/,\$//" > "$TEST_ROOT/keys-without-binding.json"
  assert_same_text "$TEST_ROOT/keys-without-binding.json" "$FIXTURES/keys.json"
  [ "$(tail -c 1 "$file")" = "$(tail -c 1 "$FIXTURES/keys.json")" ] || fail "expected keys.json to keep its ending, as Herdr writes it"
  assert_json_balanced "$file"
  assert_missing "$HERDR_APP_HOME/keys.json.error"
}

assert_keys_unchanged() { assert_same_file "$FIXTURES/keys.json" "$(keys_file)"; }

assert_note_once() {
  local file
  file=$(notes_file)
  assert_exists "$file"
  assert_line_count "$file" "$NOTE_START" 1
  assert_line_count "$file" "$NOTE_END" 1
}
assert_no_note() {
  [ ! -e "$(notes_file)" ] || assert_line_count "$(notes_file)" "$NOTE_START" 0
}

# installed_home: a home with the plugin installed by the script itself.
installed_home() {
  new_home
  run_install install
  assert_status 0
}

# assert_installed: every piece of the plugin is in place.
assert_installed() {
  assert_patched_clone
  assert_clone_helpers
  assert_branches_mod
  assert_patched_layout
  assert_keys_binding
  assert_note_once
}

# --- Seeding half-installed and foreign states --------------------------------------------------

# hand_clone_mod: create the status-bar clone the way Herdr does (unpatched).
hand_clone_mod() {
  herdr-app 'do' mod.clone '{"name":"workspace-status","as":"my-workspace-status"}' > /dev/null
  assert_same_file "$(clone_dir)/main.js" "$FIXTURES/workspace-status-main.js"
}

# hand_clone_layout: create the layout clone the way Herdr does (unpatched, provenance recorded).
hand_clone_layout() {
  herdr-app 'do' layout.clone '{"name":"main","as":"my-layout"}' > /dev/null
  assert_line_count "$(layout_file)" "$LAYOUT_ANCHOR" 1
}

# with_files_drag_layout: a my-layout made by files-drag (cloned from main by Herdr, Files block pointed
# at its clone my-files) with that mod clone present; layout main shown; the stub's log emptied.
with_files_drag_layout() {
  hand_clone_layout
  sed 's/"mod": "files"/"mod": "my-files"/' "$(layout_file)" > "$TEST_ROOT/layout.json" && mv "$TEST_ROOT/layout.json" "$(layout_file)"
  mkdir -p "$HERDR_APP_HOME/mods/my-files"
  printf '// files-drag clone of the stock files mod\n.drag_paths([])\n' > "$HERDR_APP_HOME/mods/my-files/main.js"
  printf '{ "place": "none", "cloned_from": { "name": "files", "version": "0.1.18" } }\n' > "$HERDR_APP_HOME/mods/my-files/mod.json"
  stub_show main
  stub_log_clear
}

# files_drag_note_text: the files-drag block for the agent notes, as its installer writes it.
files_drag_note_text() {
  cat <<'EOF'
<!-- files-drag start -->
## Files panel: drag any row onto a terminal (files-drag)

- `mods/my-files` is a clone of the stock `files` mod with one line added to `main.js`.
<!-- files-drag end -->
EOF
}

# with_files_drag_note: the files-drag block in the agent notes.
with_files_drag_note() { files_drag_note_text > "$(notes_file)"; }

# add_generated_files: what Herdr writes into a mod folder on its first load (jsconfig.json, gpui-kit.d.ts).
add_generated_files() {
  local d
  for d in "$(clone_dir)" "$(branches_dir)"; do
    printf '{ "compilerOptions": { "checkJs": true } }\n' > "$d/jsconfig.json"
    printf 'declare module "gpui-kit" { }\n' > "$d/gpui-kit.d.ts"
  done
}

# corrupt_stock WHICH HOW: remove the anchor line (HOW=remove) or duplicate it (HOW=twice) in a stock
# file; WHICH is import, render, label (lines of mods/workspace-status/main.js) or layout.
corrupt_stock() {
  local file line n copy
  case "$1" in
    import) file="$HERDR_APP_HOME/mods/workspace-status/main.js"; line="$MOD_ANCHOR_IMPORT" ;;
    render) file="$HERDR_APP_HOME/mods/workspace-status/main.js"; line="$MOD_ANCHOR_RENDER" ;;
    label) file="$HERDR_APP_HOME/mods/workspace-status/main.js"; line="$MOD_ANCHOR_LABEL" ;;
    layout) file="$HERDR_APP_HOME/layouts/main.json"; line="$LAYOUT_ANCHOR" ;;
    *) fail "corrupt_stock: unknown anchor $1" ;;
  esac
  copy="$TEST_ROOT/corrupt.tmp"
  n=$(grep -nF -- "$line" "$file" | cut -d: -f1)
  if [ "$2" = remove ]; then
    sed "$n d" "$file" > "$copy" && mv "$copy" "$file"
  else
    sed "$n p" "$file" > "$copy" && mv "$copy" "$file"
  fi
  assert_line_count "$file" "$line" "$([ "$2" = remove ] && echo 0 || echo 2)"
}

# keys_bind SECTION ACTION: bind cmd-shift-g to ACTION in SECTION of the home's keys.json (as the first
# entry of the section, so the file stays valid).
keys_bind() {
  local file open
  file=$(keys_file)
  case "$1" in
    global) open='  "global": {' ;;
    terminal) open='  "terminal": {' ;;
    *) fail "keys_bind: unknown section $1" ;;
  esac
  KEYS_OPEN="$open" KEYS_ACTION="$2" awk '
    function out(s) { if (n++) printf "\n"; printf "%s", s }
    { out($0); if ($0 == ENVIRON["KEYS_OPEN"]) out("    \"cmd-shift-g\": \"" ENVIRON["KEYS_ACTION"] "\",") }' "$file" > "$TEST_ROOT/keys.json" \
    && mv "$TEST_ROOT/keys.json" "$file"
  assert_line_count "$file" "$KEYS_ENTRY_LINE" 1
}
KEYS_ENTRY_LINE='"cmd-shift-g"'

# stash_path: prints the path of the single mods-old/my-workspace-status.old-<non-empty suffix> entry.
stash_path() {
  local found
  found=$(ls -d "$HERDR_APP_HOME"/mods-old/my-workspace-status.old-* 2>/dev/null)
  [ "$(printf '%s\n' "$found" | grep -c .)" -eq 1 ] || fail "expected exactly one stashed clone mods-old/my-workspace-status.old-<time>, got: ${found:-none}"
  [ "$(basename "$found")" != "my-workspace-status.old-" ] || fail "expected a timestamp after my-workspace-status.old-"
  printf '%s\n' "$found"
}

# assert_nothing_stashed: no clone is left under mods-old/ (the folder may be missing or empty).
assert_nothing_stashed() {
  local found
  found=$(ls -A "$HERDR_APP_HOME/mods-old" 2>/dev/null)
  [ -z "$found" ] || fail "expected nothing stashed under mods-old/, found: $found"
}

# assert_no_leftover_temp_files: no temporary or set-aside file of the script is left in the Herdr home,
# whether the run succeeded, failed and rolled back, or was interrupted (hidden names Herdr ignores).
assert_no_leftover_temp_files() {
  local found
  found=$(find "$HERDR_APP_HOME" \( -name '.*tmp*' -o -name '.*old*' -o -name '*.stub-tmp' \) 2>/dev/null | grep -v '/\.stub-')
  [ -z "$found" ] || fail "expected no temporary file left in the Herdr home, found: $found"
}
