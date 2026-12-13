# Shared helpers for the install.sh tests of space-folder (grown from branch-switch/tests/lib.sh).
# Sourced by tests/run.sh; pure bash (macOS /bin/bash 3.2 compatible).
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

# The whole-line anchors of the stock spaces mod and the layout anchor (see tests/fixtures).
MOD_ANCHOR_IMPORT='import { spaces, machines, panes, run, openOverlay, exec, hc, theme, shared, setShared, watchFolder, window, layout } from "herdr";'
MOD_ANCHOR_PLUS='          .on_click(() => run("space.new")).child(svg("mods/workspace-chrome/plus.svg").size(14))))'
MOD_INSERT_IMPORT='import { newSpace } from "./space-folder.js";'
MOD_EDIT_PLUS='          .on_click(() => newSpace()).child(svg("mods/workspace-chrome/plus.svg").size(14))))'
LAYOUT_ANCHOR='"mod": "spaces"'
LAYOUT_REPLACEMENT='"mod": "my-spaces"'
# The whole-line anchors of the stock sheet-side mod (the sidebar of the 0.1.20 stock main layout)
# and its layout block: the spaces-part block is the three-line sequence below — the other three
# parts (top, agents, foot) share the "mod" and "props" lines, only "part" differs — so the sequence
# as a whole is the anchor. The flow import and the decision module the clone imports are the same
# two files as the spaces clone's (the machine guard and the picker flow are shared, not forked).
SHEET_MOD_ANCHOR_IMPORT='import { agents, checking, keys, layout, openOverlay, props, run, spaces, theme, updates, window } from "herdr";'
SHEET_MOD_ANCHOR_PLUS='        .child(this.button(t, "sheet-new-space", "plus", "New space", () => run("space.new"))))'
SHEET_MOD_EDIT_PLUS='        .child(this.button(t, "sheet-new-space", "plus", "New space", () => newSpace())))'
SHEET_LAYOUT_MOD='                "mod": "sheet-side",'
SHEET_LAYOUT_PROPS='                "props": {'
SHEET_LAYOUT_PART='                  "part": "spaces"'
SHEET_LAYOUT_REPLACEMENT='                "mod": "my-sheet-side",'
NOTE_START='<!-- space-folder start -->'
NOTE_END='<!-- space-folder end -->'
KEYS_OURS_ENTRY='"cmd-n": "mod.open:space-folder"'
KEYS_STOCK_ENTRY='"cmd-n": "space.new"'
KEYS_STOCK_LINE='    "cmd-n": "space.new",'
KEYS_OURS_LINE='    "cmd-n": "mod.open:space-folder",'
KEYS_NOTE_LINE_STOCK='<!-- space-folder keys: cmd-n-previous: space.new -->'
KEYS_NOTE_LINE_ABSENT='<!-- space-folder keys: cmd-n-previous: absent -->'

fail() { printf 'not ok: %s\n' "$*" >&2; exit 1; }

clone_dir() { printf '%s\n' "$HERDR_APP_HOME/mods/my-spaces"; }
sheet_clone_dir() { printf '%s\n' "$HERDR_APP_HOME/mods/my-sheet-side"; }
overlay_dir() { printf '%s\n' "$HERDR_APP_HOME/mods/space-folder"; }
layout_file() { printf '%s\n' "$HERDR_APP_HOME/layouts/my-layout.json"; }
keys_file() { printf '%s\n' "$HERDR_APP_HOME/keys.json"; }
notes_file() { printf '%s\n' "$HERDR_APP_HOME/AGENTS.local.md"; }

# new_home: a stock Herdr home with the spaces mod, the main layout and keys.json, a "running
# window", layout main shown.
new_home() {
  mkdir -p "$HERDR_APP_HOME/mods/spaces" "$HERDR_APP_HOME/layouts"
  cp "$FIXTURES/spaces-main.js" "$HERDR_APP_HOME/mods/spaces/main.js"
  cp "$FIXTURES/spaces-mod.json" "$HERDR_APP_HOME/mods/spaces/mod.json"
  cp "$FIXTURES/layout-main.json" "$HERDR_APP_HOME/layouts/main.json"
  cp "$FIXTURES/keys.json" "$HERDR_APP_HOME/keys.json"
  touch "$HERDR_APP_HOME/herdr-app.sock"
  stub_show main
}

# new_sheet_home: the same, in Herdr 0.1.20's world: the stock main layout's sidebar is the sheet-side
# mod rendering four parts, and there is no standalone spaces mod in the home.
new_sheet_home() {
  new_home
  rm -rf "$HERDR_APP_HOME/mods/spaces"
  mkdir -p "$HERDR_APP_HOME/mods/sheet-side"
  cp "$FIXTURES/sheet-side-main.js" "$HERDR_APP_HOME/mods/sheet-side/main.js"
  cp "$FIXTURES/sheet-side-mod.json" "$HERDR_APP_HOME/mods/sheet-side/mod.json"
  cp "$FIXTURES/layout-main-sheet.json" "$HERDR_APP_HOME/layouts/main.json"
}

# new_both_home: a hand-built hybrid — the stock main layout carries the 0.1.20 sheet sidebar AND a
# standalone spaces list (a person mixing the two sidebar eras leaves this), so both stock mods exist
# and the layout references both renderers. Install must patch every renderer the layout references.
new_both_home() {
  new_sheet_home
  mkdir -p "$HERDR_APP_HOME/mods/spaces"
  cp "$FIXTURES/spaces-main.js" "$HERDR_APP_HOME/mods/spaces/main.js"
  cp "$FIXTURES/spaces-mod.json" "$HERDR_APP_HOME/mods/spaces/mod.json"
  cp "$FIXTURES/layout-main-both.json" "$HERDR_APP_HOME/layouts/main.json"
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
  assert_same_file "$file" "$PLUGIN_DIR/reference/spaces.main.js"
  assert_whole_line_count "$file" "$MOD_ANCHOR_PLUS" 0
  assert_whole_line_count "$file" "$MOD_EDIT_PLUS" 1
}

# assert_patched_sheet_clone: the same for the sheet-side clone. The reference is built from a real
# clone's bytes: Herdr's mod.clone rewrites the self-opening overlay name, so the clone's main.js is
# not the stock mod's before the edit.
assert_patched_sheet_clone() {
  local file
  file="$(sheet_clone_dir)/main.js"
  assert_exists "$file"
  assert_same_file "$file" "$PLUGIN_DIR/reference/sheet-side.main.js"
  assert_whole_line_count "$file" "$SHEET_MOD_ANCHOR_PLUS" 0
  assert_whole_line_count "$file" "$SHEET_MOD_EDIT_PLUS" 1
}

# assert_clone_helpers_in DIR: the flow and the decision module are in the clone, exactly as the
# plugin ships them — the same two files in both renderers' clones.
assert_clone_helpers_in() {
  local d
  d="$1"
  assert_same_file "$d/space-folder.js" "$PLUGIN_DIR/mods/my-spaces/space-folder.js"
  assert_same_file "$d/logic.js" "$PLUGIN_DIR/mods/space-folder/logic.js"
}

# assert_overlay_mod: the plugin's own overlay mod (what cmd-n opens) is in place, as the plugin
# ships it: the overlay's view and manifest, the decision module and the flow it shares with the
# sidebar clone.
assert_overlay_mod() {
  local d
  d=$(overlay_dir)
  assert_exists "$d/mod.json"
  assert_same_file "$d/main.js" "$PLUGIN_DIR/mods/space-folder/main.js"
  assert_same_file "$d/mod.json" "$PLUGIN_DIR/mods/space-folder/mod.json"
  assert_same_file "$d/logic.js" "$PLUGIN_DIR/mods/space-folder/logic.js"
  assert_same_file "$d/space-folder.js" "$PLUGIN_DIR/mods/my-spaces/space-folder.js"
}

# assert_clone_helpers: the flow and the decision module are in the spaces clone, as the plugin
# ships them.
assert_clone_helpers() { assert_clone_helpers_in "$(clone_dir)"; }

# assert_machine_flows_untouched: the per-machine entry points of the clone still run the stock
# command with the machine argument, exactly as the stock mod has them.
assert_machine_flows_untouched() {
  local file
  file="$(clone_dir)/main.js"
  assert_line_count "$file" 'run("space.new", { machine: m ?? "" })' 2
}

# assert_patched_layout: the layout clone points the spaces block at the clone and keeps the block's id.
assert_patched_layout() {
  local file
  file=$(layout_file)
  assert_exists "$file"
  assert_line_count "$file" "$LAYOUT_REPLACEMENT" 1
  assert_line_count "$file" "$LAYOUT_ANCHOR" 0
  assert_line_count "$file" '"id": "spaces"' 1
}

# assert_patched_sheet_layout: the layout clone points the spaces part of its sheet-side sidebar at
# the clone; the other three sheet-side parts, the block's id and the props stay stock.
assert_patched_sheet_layout() {
  local file
  file=$(layout_file)
  assert_exists "$file"
  assert_line_count "$file" "$SHEET_LAYOUT_REPLACEMENT" 1
  assert_line_count "$file" '"mod": "sheet-side"' 3
  assert_line_count "$file" "$SHEET_LAYOUT_PART" 1
  assert_line_count "$file" '"id": "spaces"' 1
}

# assert_patched_both_layout: the layout clone points BOTH of its sidebar references at the clones —
# the standalone spaces block at my-spaces, the sheet sidebar's spaces part at my-sheet-side — while
# the other three sheet parts and the block ids stay stock.
assert_patched_both_layout() {
  local file
  file=$(layout_file)
  assert_exists "$file"
  assert_line_count "$file" '"mod": "my-spaces"' 1
  assert_line_count "$file" '"mod": "spaces"' 0
  assert_line_count "$file" "$SHEET_LAYOUT_REPLACEMENT" 1
  assert_line_count "$file" '"mod": "sheet-side"' 3
  assert_line_count "$file" "$SHEET_LAYOUT_PART" 1
  assert_line_count "$file" '"id": "spaces"' 1
  assert_line_count "$file" '"id": "spaces-aside-list"' 1
}

# assert_stock_untouched: the stock mod, layout and keys are as shipped.
assert_stock_untouched() {
  assert_same_file "$FIXTURES/spaces-main.js" "$HERDR_APP_HOME/mods/spaces/main.js"
  assert_same_file "$FIXTURES/spaces-mod.json" "$HERDR_APP_HOME/mods/spaces/mod.json"
  assert_same_file "$FIXTURES/layout-main.json" "$HERDR_APP_HOME/layouts/main.json"
}

# assert_stock_untouched_sheet: the same for the sheet-side world's stock files.
assert_stock_untouched_sheet() {
  assert_same_file "$FIXTURES/sheet-side-main.js" "$HERDR_APP_HOME/mods/sheet-side/main.js"
  assert_same_file "$FIXTURES/sheet-side-mod.json" "$HERDR_APP_HOME/mods/sheet-side/mod.json"
  assert_same_file "$FIXTURES/layout-main-sheet.json" "$HERDR_APP_HOME/layouts/main.json"
}

# assert_stock_untouched_both: the same for the both-renderer world's stock files.
assert_stock_untouched_both() {
  assert_same_file "$FIXTURES/spaces-main.js" "$HERDR_APP_HOME/mods/spaces/main.js"
  assert_same_file "$FIXTURES/spaces-mod.json" "$HERDR_APP_HOME/mods/spaces/mod.json"
  assert_same_file "$FIXTURES/sheet-side-main.js" "$HERDR_APP_HOME/mods/sheet-side/main.js"
  assert_same_file "$FIXTURES/sheet-side-mod.json" "$HERDR_APP_HOME/mods/sheet-side/mod.json"
  assert_same_file "$FIXTURES/layout-main-both.json" "$HERDR_APP_HOME/layouts/main.json"
}

assert_keys_unchanged() { assert_same_file "$FIXTURES/keys.json" "$(keys_file)"; }

# assert_json_balanced FILE: braces and brackets pair up in FILE (the shape check of a hand-edited
# keys.json; the exact contents are asserted separately).
assert_json_balanced() {
  local o c
  o=$(tr -cd '{' < "$1" | wc -c | tr -d ' '); c=$(tr -cd '}' < "$1" | wc -c | tr -d ' ')
  [ "$o" = "$c" ] || fail "expected balanced braces in $1, found $o opening and $c closing"
  o=$(tr -cd '[' < "$1" | wc -c | tr -d ' '); c=$(tr -cd ']' < "$1" | wc -c | tr -d ' ')
  [ "$o" = "$c" ] || fail "expected balanced brackets in $1, found $o opening and $c closing"
}

# assert_keys_cmd_n_ours: cmd-n is bound to the plugin's overlay, on the very line the stock binding
# had (mid-section), with the rest of the file byte-identical to the fixture, and Herdr accepted it
# (neither error name is next to it).
assert_keys_cmd_n_ours() {
  local file
  file=$(keys_file)
  assert_exists "$file"
  assert_line_count "$file" "$KEYS_OURS_ENTRY" 1
  assert_line_count "$file" "$KEYS_STOCK_ENTRY" 0
  # With the value swapped back, the file is the fixture again — byte for byte.
  sed 's/"cmd-n": "mod.open:space-folder"/"cmd-n": "space.new"/' "$file" > "$TEST_ROOT/keys-restored.json"
  assert_same_file "$TEST_ROOT/keys-restored.json" "$FIXTURES/keys.json"
  assert_json_balanced "$file"
  assert_missing "$HERDR_APP_HOME/keys.error"
  assert_missing "$HERDR_APP_HOME/keys.json.error"
}

# assert_keys_cmd_n_ours_added: the chord was absent and the binding was appended as the last entry
# of "global": the entry is there exactly once, the entry before it ends with the comma it needed,
# the next line closes the section, and the file minus the entry (and that comma) is the fixture
# without the stock cmd-n line — byte for byte. Herdr accepted the file.
assert_keys_cmd_n_ours_added() {
  local file n next before
  file=$(keys_file)
  assert_line_count "$file" "$KEYS_OURS_ENTRY" 1
  n=$(grep -nF -- "$KEYS_OURS_ENTRY" "$file" | cut -d: -f1)
  next=$(sed -n "$((n + 1))p" "$file")
  case "$next" in
    '  },' | '  }') ;;
    *) fail "expected the cmd-n binding to be the last entry of global (the next line closes the section), got: $next" ;;
  esac
  before=$(sed -n "$((n - 1))p" "$file")
  case "$before" in
    *,) ;;
    *) fail "expected the entry before the cmd-n binding to end with a comma, got: $before" ;;
  esac
  # Without the binding (and the comma it made the previous entry need), the file is the original.
  grep -vF -- "$KEYS_OURS_ENTRY" "$file" | sed "$((n - 1))s/,\$//" > "$TEST_ROOT/keys-without-binding.json"
  grep -vF -- "$KEYS_STOCK_LINE" "$FIXTURES/keys.json" > "$TEST_ROOT/keys-original.json"
  assert_same_file "$TEST_ROOT/keys-without-binding.json" "$TEST_ROOT/keys-original.json"
  assert_json_balanced "$file"
  assert_missing "$HERDR_APP_HOME/keys.error"
  assert_missing "$HERDR_APP_HOME/keys.json.error"
}

# keys_checksum: keys.json's checksum, for "left exactly as it was" assertions.
keys_checksum() { cksum < "$(keys_file)"; }
assert_keys_untouched() { [ "$(keys_checksum)" = "$1" ] || fail "expected keys.json to be untouched"; }

# keys_cmd_n_absent: the home's keys.json with the stock cmd-n line removed (the chord is unbound:
# the app reports no hidden default behind the file).
keys_cmd_n_absent() {
  grep -vF -- "$KEYS_STOCK_LINE" "$(keys_file)" > "$TEST_ROOT/keys.json" && mv "$TEST_ROOT/keys.json" "$(keys_file)"
  assert_line_count "$(keys_file)" '"cmd-n"' 0
}

# keys_cmd_n_custom ACTION: the home's keys.json with cmd-n bound to ACTION (the string form) — a
# person's binding, wherever the line sits: before the install (over the stock command) or after it
# (over this plugin's binding).
keys_cmd_n_custom() {
  sed "s/\"cmd-n\": \"space.new\"/\"cmd-n\": \"$1\"/; s/\"cmd-n\": \"mod.open:space-folder\"/\"cmd-n\": \"$1\"/" "$(keys_file)" > "$TEST_ROOT/keys.json" && mv "$TEST_ROOT/keys.json" "$(keys_file)"
  assert_line_count "$(keys_file)" "\"cmd-n\": \"$1\"" 1
}

# keys_cmd_n_object_form: the home's keys.json with cmd-n bound to the object form of the stock
# command (a deliberate hand edit: the string form is what the app itself writes).
keys_cmd_n_object_form() {
  sed 's/"cmd-n": "space.new"/"cmd-n": { "command": "space.new", "args": {} }/' "$(keys_file)" > "$TEST_ROOT/keys.json" && mv "$TEST_ROOT/keys.json" "$(keys_file)"
  assert_line_count "$(keys_file)" '"command": "space.new"' 1
}

# keys_cmd_n_in_terminal ACTION: the home's keys.json with a second, terminal-section cmd-n binding
# (a binding there shadows the global one whenever a terminal has the keyboard).
keys_cmd_n_in_terminal() {
  KEYS_ACTION="$1" awk '
    function out(s) { if (n++) printf "\n"; printf "%s", s }
    { out($0); if ($0 == "  \"terminal\": {") out("    \"cmd-n\": \"" ENVIRON["KEYS_ACTION"] "\",") }' "$(keys_file)" > "$TEST_ROOT/keys.json" \
    && mv "$TEST_ROOT/keys.json" "$(keys_file)"
  assert_line_count "$(keys_file)" '"cmd-n"' 2
}

# keys_remove_ours: the home's keys.json with the plugin's cmd-n line removed (the user rolled the
# binding back to nothing by hand; the line is mid-section, so the file stays valid).
keys_remove_ours() {
  grep -vF -- "$KEYS_OURS_LINE" "$(keys_file)" > "$TEST_ROOT/keys.json" && mv "$TEST_ROOT/keys.json" "$(keys_file)"
  assert_line_count "$(keys_file)" '"cmd-n"' 0
}

# keys_add_other_chord_ours: the home's keys.json with another chord bound to the plugin's mod by
# hand (what a person might add after finding the overlay by name).
keys_add_other_chord_ours() {
  KEYS_ACTION='mod.open:space-folder' awk '
    function out(s) { if (n++) printf "\n"; printf "%s", s }
    { out($0); if ($0 == "  \"global\": {") out("    \"cmd-alt-n\": \"" ENVIRON["KEYS_ACTION"] "\",") }' "$(keys_file)" > "$TEST_ROOT/keys.json" \
    && mv "$TEST_ROOT/keys.json" "$(keys_file)"
  assert_line_count "$(keys_file)" '"cmd-alt-n": "mod.open:space-folder"' 1
}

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
  assert_overlay_mod
  assert_patched_layout
  assert_keys_cmd_n_ours
  assert_note_once
}

# --- Seeding half-installed and foreign states --------------------------------------------------

# hand_clone_mod: create the spaces clone the way Herdr does (unpatched).
hand_clone_mod() {
  herdr-app 'do' mod.clone '{"name":"spaces","as":"my-spaces"}' > /dev/null
  assert_same_file "$(clone_dir)/main.js" "$FIXTURES/spaces-main.js"
}

# hand_clone_layout: create the layout clone the way Herdr does (unpatched, provenance recorded).
hand_clone_layout() {
  herdr-app 'do' layout.clone '{"name":"main","as":"my-layout"}' > /dev/null
  assert_line_count "$(layout_file)" "$LAYOUT_ANCHOR" 1
}

# hand_clone_sheet_layout: the same in the sheet-side world — a my-layout cloned by Herdr from the
# 0.1.20-style stock main (its sidebar is sheet-side's spaces part), unpatched and shown, the way
# files-drag or the user's own clone would leave it. The stub's log is emptied, so a test counts only
# its own run's calls.
hand_clone_sheet_layout() {
  herdr-app 'do' layout.clone '{"name":"main","as":"my-layout"}' > /dev/null
  assert_line_count "$(layout_file)" '"mod": "sheet-side"' 4
  assert_line_count "$(layout_file)" "$SHEET_LAYOUT_PART" 1
  stub_log_clear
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
  printf '{ "compilerOptions": { "checkJs": true } }\n' > "$(clone_dir)/jsconfig.json"
  printf 'declare module "gpui-kit" { }\n' > "$(clone_dir)/gpui-kit.d.ts"
}

# corrupt_stock WHICH HOW: remove the anchor line (HOW=remove) or duplicate it (HOW=twice) in a stock
# file; WHICH is import or plus (lines of mods/spaces/main.js), layout (the "mod": "spaces" line of
# layouts/main.json), sheet-import or sheet-plus (lines of mods/sheet-side/main.js), sheet-part (the
# "part": "spaces" line of the sheet-side block of layouts/main.json) or sheet-seq (that whole
# three-line block — twice duplicates it, which is what makes the sequence anchor not unique).
corrupt_stock() {
  local file line n copy
  case "$1" in
    import) file="$HERDR_APP_HOME/mods/spaces/main.js"; line="$MOD_ANCHOR_IMPORT" ;;
    plus) file="$HERDR_APP_HOME/mods/spaces/main.js"; line="$MOD_ANCHOR_PLUS" ;;
    layout) file="$HERDR_APP_HOME/layouts/main.json"; line="$LAYOUT_ANCHOR" ;;
    sheet-import) file="$HERDR_APP_HOME/mods/sheet-side/main.js"; line="$SHEET_MOD_ANCHOR_IMPORT" ;;
    sheet-plus) file="$HERDR_APP_HOME/mods/sheet-side/main.js"; line="$SHEET_MOD_ANCHOR_PLUS" ;;
    sheet-part) file="$HERDR_APP_HOME/layouts/main.json"; line="$SHEET_LAYOUT_PART" ;;
    sheet-seq) file="$HERDR_APP_HOME/layouts/main.json"; line="$SHEET_LAYOUT_PART" ;;
    *) fail "corrupt_stock: unknown anchor $1" ;;
  esac
  copy="$TEST_ROOT/corrupt.tmp"
  n=$(grep -nF -- "$line" "$file" | cut -d: -f1)
  if [ "$1" = sheet-seq ]; then
    # The block is the "part" line and the two lines above it; twice means the whole block again.
    if [ "$2" = remove ]; then
      sed "$((n - 2)),$((n)) d" "$file" > "$copy" && mv "$copy" "$file"
    else
      { sed -n "1,$((n))p" "$file"; sed -n "$((n - 2)),$((n))p" "$file"; sed -n "$((n + 1)),\$p" "$file"; } > "$copy" && mv "$copy" "$file"
    fi
  elif [ "$2" = remove ]; then
    sed "$n d" "$file" > "$copy" && mv "$copy" "$file"
  else
    sed "$n p" "$file" > "$copy" && mv "$copy" "$file"
  fi
  if [ "$1" = sheet-part ] || [ "$1" = sheet-seq ]; then
    if [ "$2" = remove ]; then
      ! grep -qF -- "$line" "$file" || fail "expected the part line to be gone from $file"
    else
      assert_line_count "$file" "$line" 2
    fi
  else
    assert_line_count "$file" "$line" "$([ "$2" = remove ] && echo 0 || echo 2)"
  fi
}

# assert_nothing_stashed: no clone is left under mods-old/ (the folder may be missing or empty).
assert_nothing_stashed() {
  local found
  found=$(ls -A "$HERDR_APP_HOME/mods-old" 2>/dev/null)
  [ -z "$found" ] || fail "expected nothing stashed under mods-old/, found: $found"
}

# stash_path NAME: prints the path of the single mods-old/<name>.old-<non-empty suffix> entry (the
# previous clone a refresh set aside).
stash_path() {
  local found
  found=$(ls -d "$HERDR_APP_HOME"/mods-old/"$1".old-* 2>/dev/null)
  [ "$(printf '%s\n' "$found" | grep -c .)" -eq 1 ] || fail "expected exactly one stashed clone mods-old/$1.old-<time>, got: ${found:-none}"
  [ "$(basename "$found")" != "$1.old-" ] || fail "expected a timestamp after $1.old-"
  printf '%s\n' "$found"
}

# assert_no_leftover_temp_files: no temporary or set-aside file of the script is left in the Herdr home,
# whether the run succeeded, failed and rolled back, or was interrupted (hidden names Herdr ignores).
assert_no_leftover_temp_files() {
  local found
  found=$(find "$HERDR_APP_HOME" \( -name '.*tmp*' -o -name '.*old*' -o -name '*.stub-tmp' \) 2>/dev/null | grep -v '/\.stub-')
  [ -z "$found" ] || fail "expected no temporary file left in the Herdr home, found: $found"
}
