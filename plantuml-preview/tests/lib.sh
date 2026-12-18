# Shared helpers for the install.sh tests. Sourced by tests/run.sh; pure bash (macOS /bin/bash 3.2 compatible).
#
# Every test gets a fresh temporary Herdr home ($HERDR_APP_HOME) seeded from tests/fixtures and a
# `herdr-app` stub first in PATH (tests/stub/herdr-app). Tests assert only what the script's command
# line exposes: exit code, stdout/stderr, the resulting file tree and the stub's observable state.

# The plugin's folder (install.sh, herdr-plugin.toml): the tests sit in its tests/ and may be run from anywhere.
PLUGIN_DIR=$(cd "$TESTS_DIR/.." && pwd)
FIXTURES="$TESTS_DIR/fixtures"
SCRIPT="$PLUGIN_DIR/install.sh"

# The clone names files-drag uses (this plugin installs beside it, or standalone under the same
# names). Functions, not constants: HERDR_APP_HOME is exported per test, after this file is sourced.
clone_dir() { printf '%s\n' "$HERDR_APP_HOME/mods/my-files"; }
layout_file() { printf '%s\n' "$HERDR_APP_HOME/layouts/my-layout.json"; }

# Whole-line anchor lines of the stock Files mod (research notes §2, 0.1.21) — the three this plugin
# patches after, none of them files-drag's, plus files-drag's own anchor and insert line (for the
# cohabitation tests, which simulate an installed files-drag by hand).
ANCHOR_SHOWN='        const text = await readTextFile(under(root, path), { on });'
ANCHOR_HEADER='        .child(div().flex_1().min_w(0).truncate().text_right().text_size(bare ? 12.5 : 12).text_color(t.dim).child(this.file ?? this.root?.split(/[\\/]/).pop() ?? "")))'
ANCHOR_CONTENT='      .when(Boolean(this.file), el => el.child(this.code'
DRAG_ANCHOR='.on_click((_e, cx) => entry.dir ? this.toggle(path, cx) : this.show(path, cx))'
DRAG_INSERT='        .drag_paths([`${this.root}/${path}`], { on: this.on })'

# The plugin's marked block: every region is delimited by these two exact lines.
BLOCK_START='// plantuml-preview: start'
BLOCK_END='// plantuml-preview: end'
NOTE_START='<!-- plantuml-preview start -->'
NOTE_END='<!-- plantuml-preview end -->'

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

# assert_whole_line_count FILE TEXT N: TEXT is exactly N whole lines of FILE.
assert_whole_line_count() {
  local n
  n=$(grep -xFc -- "$2" "$1") || true
  [ "$n" -eq "$3" ] || fail "expected the whole line '$2' on $3 line(s) of $1, found $n"
}

# assert_line_count FILE TEXT N: TEXT occurs on exactly N lines of FILE.
assert_line_count() {
  local n
  n=$(grep -cF -- "$2" "$1") || true
  [ "$n" -eq "$3" ] || fail "expected '$2' on $3 line(s) of $1, found $n"
}

# snapshot: checksums of everything in the Herdr home that a user owns (mods, layouts, notes, stash).
snapshot() {
  (cd "$HERDR_APP_HOME" && find mods layouts mods-old AGENTS.local.md plantuml-preview -type f 2>/dev/null | LC_ALL=C sort \
     | while IFS= read -r f; do cksum "$f"; done)
}

# The stub keeps the shown layout in $HERDR_APP_HOME/.stub-state.
stub_show() { printf 'layout=%s\n' "$1" > "$HERDR_APP_HOME/.stub-state"; }
shown_layout() { sed -n 's/^layout=//p' "$HERDR_APP_HOME/.stub-state" 2>/dev/null; }
assert_shown() { [ "$(shown_layout)" = "$1" ] || fail "expected layout '$1' to be shown, got '$(shown_layout)'"; }

stub_log() { cat "$HERDR_APP_HOME/.stub-log" 2>/dev/null; }
stub_log_clear() {
  : > "$HERDR_APP_HOME/.stub-log"
  rm -f "$HERDR_APP_HOME/.stub-status-count" # the status call counter starts per run
}
# assert_stub_calls TEXT N: the stub's log has N lines containing TEXT.
assert_stub_calls() {
  local n
  n=$(stub_log | grep -cF -- "$1") || true
  [ "$n" -eq "$2" ] || fail "expected $2 herdr-app call(s) with '$1', found $n:$(stub_log | sed 's/^/  /' | sed '1s/^/\\n/')"
}

# assert_no_leftover_temp_files: no hidden temporary write file is left in the watched folders.
assert_no_leftover_temp_files() {
  local found
  found=$(find "$HERDR_APP_HOME/mods" "$HERDR_APP_HOME/layouts" "$HERDR_APP_HOME/mods-old" -name '.*tmp' 2>/dev/null)
  [ -z "$found" ] || fail "expected no temporary file left in the Herdr home, found: $found"
}

# --- The installed tree -------------------------------------------------------------------------

# assert_patched_mod: the clone carries the plugin's three marked regions, each right after its
# anchor, delimited by the exact marker lines (the starts and ends are indented like their anchors).
assert_patched_mod() {
  local file n line next close
  file="$(clone_dir)/main.js"
  assert_exists "$file"
  assert_line_count "$file" "$BLOCK_START" 3
  assert_line_count "$file" "$BLOCK_END" 3
  for n in 1 2 3; do
    case "$n" in
      1) line=$(grep -nF -- "$ANCHOR_SHOWN" "$file" | cut -d: -f1) ;;
      2) line=$(grep -nF -- "$ANCHOR_HEADER" "$file" | cut -d: -f1) ;;
      3) line=$(grep -nF -- "$ANCHOR_CONTENT" "$file" | cut -d: -f1) ;;
    esac
    # The marker lines are indented like their anchor; trim before comparing.
    next=$(sed -n "$((line + 1))p" "$file"); next=${next#"${next%%[! ]*}"}
    close=$(sed -n "$((line + 2))p" "$file"); close=${close#"${close%%[! ]*}"}
    [ "$next" = "$BLOCK_START" ] || fail "expected the block to start right after anchor $n (line $line), got: $next"
    [ "$close" = "$BLOCK_END" ] || fail "expected the block to close right after its start (anchor $n), got: $close"
  done
}

# assert_patched_layout: the layout clone points the Files block at my-files and keeps the block's own id.
assert_patched_layout() {
  local file
  file="$(layout_file)"
  assert_exists "$file"
  assert_line_count "$file" '"mod": "my-files"' 1
  assert_line_count "$file" '"mod": "files"' 0
  assert_line_count "$file" '"id": "files"' 1
  assert_line_count "$file" '"active": "files"' 1
}

# assert_modules: the two sibling modules sit in the clone next to main.js.
assert_modules() {
  assert_exists "$(clone_dir)/plantuml-preview.js"
  assert_exists "$(clone_dir)/plantuml-preview-logic.js"
  # Same sources as the plugin's repo copies: a later version of the plugin fills them there.
  cmp -s "$(clone_dir)/plantuml-preview.js" "$PLUGIN_DIR/mods/my-files/plantuml-preview.js" || fail "expected plantuml-preview.js to be the plugin's glue module"
  cmp -s "$(clone_dir)/plantuml-preview-logic.js" "$PLUGIN_DIR/mods/my-files/plantuml-preview-logic.js" || fail "expected plantuml-preview-logic.js to be the plugin's logic module"
}

assert_note_once() {
  local file="$HERDR_APP_HOME/AGENTS.local.md"
  assert_exists "$file"
  assert_line_count "$file" "$NOTE_START" 1
  assert_line_count "$file" "$NOTE_END" 1
}

# assert_no_note: the plugin's block is gone from the agent notes (the file may be missing entirely).
assert_no_note() {
  if [ -f "$HERDR_APP_HOME/AGENTS.local.md" ]; then
    assert_line_count "$HERDR_APP_HOME/AGENTS.local.md" "$NOTE_START" 0
    assert_line_count "$HERDR_APP_HOME/AGENTS.local.md" "$NOTE_END" 0
  fi
}

# notes_file: where the agent notes live (the path both installers write).
notes_file() { printf '%s\n' "$HERDR_APP_HOME/AGENTS.local.md"; }

# --- Homes that simulate an installed files-drag (never by running its installer) ----------------

# hand_clone_mod / hand_clone_layout: create the clones the way Herdr does (unpatched, provenance recorded).
hand_clone_mod() {
  herdr-app 'do' mod.clone '{"name":"files","as":"my-files"}' > /dev/null
  assert_whole_line_count "$(clone_dir)/main.js" "$ANCHOR_SHOWN" 1
}

hand_clone_layout() {
  herdr-app 'do' layout.clone '{"name":"main","as":"my-layout"}' > /dev/null
  assert_line_count "$(layout_file)" '"mod": "files"' 1
}

# with_files_drag_patch: a my-files clone patched by files-drag by hand — its insert line right after
# its anchor line — with the layout pointed at my-files and the files-drag note in place.
with_files_drag_patch() {
  hand_clone_mod
  hand_clone_layout
  sed 's/"mod": "files"/"mod": "my-files"/' "$(layout_file)" > "$TEST_ROOT/layout.json" \
    && mv "$TEST_ROOT/layout.json" "$(layout_file)"
  local line
  line=$(grep -nF -- "$DRAG_ANCHOR" "$(clone_dir)/main.js" | cut -d: -f1)
  { sed -n "1,${line}p" "$(clone_dir)/main.js"; printf '%s\n' "$DRAG_INSERT"
    sed -n "$((line + 1)),\$p" "$(clone_dir)/main.js"; } > "$TEST_ROOT/main.js" \
    && mv "$TEST_ROOT/main.js" "$(clone_dir)/main.js"
  printf '<!-- files-drag start -->\n## Files panel: drag any row onto a terminal (files-drag)\n\n- `mods/my-files` is a clone of the stock `files` mod with one line added to `main.js`.\n<!-- files-drag end -->\n' > "$(notes_file)"
  assert_line_count "$(clone_dir)/main.js" '.drag_paths(' 1
  stub_show my-layout
  stub_log_clear
}

# assert_drag_intact: files-drag's insert line is still exactly once, right after its anchor.
assert_drag_intact() {
  local file line
  file="$(clone_dir)/main.js"
  assert_line_count "$file" '.drag_paths(' 1
  line=$(grep -nF -- "$DRAG_ANCHOR" "$file" | cut -d: -f1)
  [ "$(sed -n "$((line + 1))p" "$file")" = "$DRAG_INSERT" ] || fail "expected files-drag's insert right after its anchor"
}

# assert_nothing_stashed: no clone is left under mods-old/ (the folder may be missing or empty).
assert_nothing_stashed() {
  local found
  found=$(ls -A "$HERDR_APP_HOME/mods-old" 2>/dev/null)
  [ -z "$found" ] || fail "expected nothing stashed under mods-old/, found: $found"
}

# engine_dir: where the plugin's engine folder lives (downloaded by a later version; uninstall deletes it).
engine_dir() { printf '%s\n' "$HERDR_APP_HOME/plantuml-preview"; }
