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
ANCHOR_SHOW='  show(path, cx) {'
ANCHOR_HEADER='        .child(div().flex_1().min_w(0).truncate().text_right().text_size(bare ? 12.5 : 12).text_color(t.dim).child(this.file ?? this.root?.split(/[\\/]/).pop() ?? "")))'
ANCHOR_CONTENT='      .when(Boolean(this.file), el => el.child(this.code'
DRAG_ANCHOR='.on_click((_e, cx) => entry.dir ? this.toggle(path, cx) : this.show(path, cx))'
DRAG_INSERT='        .drag_paths([`${this.root}/${path}`], { on: this.on })'

# The plugin's marked block: every region is delimited by these two exact lines.
BLOCK_START='// plantuml-preview: start'
BLOCK_END='// plantuml-preview: end'
NOTE_START='<!-- plantuml-preview start -->'
NOTE_END='<!-- plantuml-preview end -->'

# The hook's glue import: the whole line the installer puts right after the stock Files mod's herdr
# import line, and the whole line uninstall strips.
ANCHOR_IMPORT='import { spaces, panes, focused, exec, readTextFile, watchFolder, theme, settings, window, props } from "herdr";'
MOD_INSERT_IMPORT='import { previewBody, previewForget, previewIsPlantUml, previewShown, previewToggleRow } from "./plantuml-preview.js";'

# The three hook lines, one per marked region (the thin block: every line calls into the glue). The
# content hook stands between the stock condition (this.code) and the stock ternary: in Source that
# ternary runs literally, in Preview the content area is the preview body alone.
HOOK_SHOW='    previewForget(this);'
HOOK_HEADER='        .when(previewIsPlantUml(this), el => el.child(previewToggleRow(this, t, bare)))'
HOOK_CONTENT='        && 0 || previewShown(this) ? previewBody(this, t) : this.code'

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

# assert_patched_mod: the clone carries the hook's import line right after the stock herdr import,
# and the three marked regions, each right after its anchor, delimited by the exact marker lines
# (indented like their hook line) with the hook's line inside — one per region. The stock lines
# stay: the two stock lines that follow the content anchor in the stock follow the region's end
# marker in the clone, byte for byte (nothing but the block stands between them).
assert_patched_mod() {
  local file n line next hook_line close content_line stock
  file="$(clone_dir)/main.js"
  assert_exists "$file"
  line=$(grep -nF -- "$ANCHOR_IMPORT" "$file" | cut -d: -f1)
  [ "$(sed -n "$((line + 1))p" "$file")" = "$MOD_INSERT_IMPORT" ] || fail "expected the hook's import right after the stock herdr import (line $line), got: $(sed -n "$((line + 1))p" "$file")"
  assert_line_count "$file" "$BLOCK_START" 3
  assert_line_count "$file" "$BLOCK_END" 3
  for n in 1 2 3; do
    case "$n" in
      1) line=$(grep -nF -- "$ANCHOR_SHOW" "$file" | cut -d: -f1); hook_line=$HOOK_SHOW ;;
      2) line=$(grep -nF -- "$ANCHOR_HEADER" "$file" | cut -d: -f1); hook_line=$HOOK_HEADER ;;
      3) line=$(grep -nF -- "$ANCHOR_CONTENT" "$file" | cut -d: -f1); hook_line=$HOOK_CONTENT; content_line=$line ;;
    esac
    # The marker lines are indented like their hook; trim before comparing.
    next=$(sed -n "$((line + 1))p" "$file"); next=${next#"${next%%[! ]*}"}
    close=$(sed -n "$((line + 3))p" "$file"); close=${close#"${close%%[! ]*}"}
    [ "$next" = "$BLOCK_START" ] || fail "expected the block to start right after anchor $n (line $line), got: $next"
    [ "$(sed -n "$((line + 2))p" "$file")" = "$hook_line" ] || fail "expected the hook's line for anchor $n (line $line), got: $(sed -n "$((line + 2))p" "$file")"
    [ "$close" = "$BLOCK_END" ] || fail "expected the block to close right after its hook line (anchor $n), got: $close"
  done
  # Source stays the stock branch: the stock lines after the content anchor still follow the region.
  stock="$HERDR_APP_HOME/mods/files/main.js"
  line=$(grep -nF -- "$ANCHOR_CONTENT" "$stock" | cut -d: -f1)
  [ "$(sed -n "$((line + 1)),$((line + 2))p" "$stock")" = "$(sed -n "$((content_line + 4)),$((content_line + 5))p" "$file")" ] \
    || fail "expected the stock content lines to follow the marked block byte for byte"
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
  # The same bytes as the plugin's own sources under mods/my-files.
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
  assert_whole_line_count "$(clone_dir)/main.js" "$ANCHOR_SHOW" 1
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

# engine_dir: where the plugin's engine folder lives (downloaded by install; uninstall deletes it).
engine_dir() { printf '%s\n' "$HERDR_APP_HOME/plantuml-preview"; }

# --- The engine fixtures ------------------------------------------------------------------------
# The suite never downloads (the spec's rule), so a fixture archive cannot carry the real pinned
# SHA-256 of a 50 MB release archive. The seam is PLANTUML_PINS_FILE (see install.sh): the suite
# builds a small fixture archive with the stock `zip`, computes its real size and SHA-256 with the
# real shasum, and points install.sh's pinned records at those. `shasum` and `unzip` stay real
# throughout: every check the installer makes against the fixture is the check it makes against the
# real download. `shasum`, `unzip` and `zip` are the suite's system tools beyond bash; its one
# other tool is `node`, for the case that reads the logic module's own records (logic_engine_record).

# The pinned asset and executable names (research notes on spec #18, section 4). Each Linux archive
# is a flat list of the executable and the runtime's shared libraries; the executable's name, which
# the notes do not record, was read out of the real archives' central directories.
ENGINE_ASSET_macos_arm64="native-plantuml-macos-arm64-1.2026.10.zip"
ENGINE_ASSET_linux_amd64="native-plantuml-linux-amd64-1.2026.10.zip"
ENGINE_ASSET_linux_arm64="native-plantuml-linux-arm64-1.2026.10.zip"
ENGINE_EXEC_macos_arm64="plantuml"
ENGINE_EXEC_linux_amd64="plantuml"
ENGINE_EXEC_linux_arm64="plantuml"

curl_log() { cat "$HERDR_APP_HOME/.curl-log" 2>/dev/null; }

# engine_url ASSET: the pinned release URL of an archive (the URL install.sh requests).
engine_url() { printf 'https://github.com/plantuml/plantuml/releases/download/v1.2026.10/%s' "$1"; }

# write_engine_exec DIR NAME [VERSION]: the tiny executable a fixture archive carries — it prints
# the version line the real native build prints, which is all install.sh verifies it by.
write_engine_exec() {
  mkdir -p "$1"
  {
    printf '#!/bin/sh\n'
    printf 'case "${1-}" in\n'
    printf '  -version) echo "PlantUML version %s"; echo "(GPL source distribution)"; exit 0 ;;\n' "${3:-1.2026.10}"
    printf 'esac\n'
    printf 'echo "stub plantuml: $*"\n'
    printf 'exit 0\n'
  } > "$1/$2"
  chmod +x "$1/$2"
}

# engine_platform PLATFORM: the stub uname reports PLATFORM to the installer (its uname case
# computes the same ids: macos-arm64, linux-amd64, linux-arm64).
engine_platform() {
  case "$1" in
    macos-arm64) export STUB_UNAME_S="Darwin" STUB_UNAME_M="arm64" ;;
    linux-amd64) export STUB_UNAME_S="Linux" STUB_UNAME_M="x86_64" ;;
    linux-arm64) export STUB_UNAME_S="Linux" STUB_UNAME_M="aarch64" ;;
    *) fail "engine_platform: unknown platform $1" ;;
  esac
}

# engine_fixture_setup PLATFORM: simulate PLATFORM (a stub uname), build the fixture archive for it
# (the platform's executable plus one shared library, flat like the real Linux archives), compute
# its real size and SHA-256, write the matching pins file and point STUB_CURL_FILE at the fixture.
# FIXTURE_SIZE and FIXTURE_SHA record the values for the case's own assertions.
engine_fixture_setup() {
  local platform="$1" exec_name
  engine_platform "$platform"
  case "$platform" in
    macos-arm64) exec_name=$ENGINE_EXEC_macos_arm64 ;;
    linux-amd64) exec_name=$ENGINE_EXEC_linux_amd64 ;;
    linux-arm64) exec_name=$ENGINE_EXEC_linux_arm64 ;;
  esac
  local src="$TEST_ROOT/engine-src"
  rm -rf "$src" "$TEST_ROOT/engine-fixture.zip"
  write_engine_exec "$src" "$exec_name"
  printf 'stub shared library\n' > "$src/libjvm.so"
  command -v zip > /dev/null 2>&1 || fail "the suite needs zip to build the fixture archive"
  (cd "$src" && zip -q -X "$TEST_ROOT/engine-fixture.zip" "$exec_name" libjvm.so) \
    || fail "could not build the fixture archive"
  FIXTURE_SIZE=$(wc -c < "$TEST_ROOT/engine-fixture.zip")
  FIXTURE_SIZE=$((FIXTURE_SIZE + 0)) # strip the leading spaces BSD wc can print
  FIXTURE_SHA=$(shasum -a 256 < "$TEST_ROOT/engine-fixture.zip")
  FIXTURE_SHA=${FIXTURE_SHA%% *}
  # The pins file: the real asset and executable names, the fixture's real size and SHA-256 —
  # each record one quoted word so the pipes inside it are the record's field separators.
  {
    printf 'PIN_macos_arm64=%s\n' "\"$ENGINE_ASSET_macos_arm64|$FIXTURE_SIZE|$FIXTURE_SHA|$ENGINE_EXEC_macos_arm64\""
    printf 'PIN_linux_amd64=%s\n' "\"$ENGINE_ASSET_linux_amd64|$FIXTURE_SIZE|$FIXTURE_SHA|$ENGINE_EXEC_linux_amd64\""
    printf 'PIN_linux_arm64=%s\n' "\"$ENGINE_ASSET_linux_arm64|$FIXTURE_SIZE|$FIXTURE_SHA|$ENGINE_EXEC_linux_arm64\""
  } > "$TEST_ROOT/engine-pins.sh"
  export PLANTUML_PINS_FILE="$TEST_ROOT/engine-pins.sh"
  export STUB_CURL_FILE="$TEST_ROOT/engine-fixture.zip"
}

# engine_fixture_wrong_hash: the fixture with one byte flipped in the middle — the same size, so
# the byte-size check passes and the SHA-256 check is what rejects it.
engine_fixture_wrong_hash() {
  cp "$STUB_CURL_FILE" "$TEST_ROOT/engine-wrong-hash.zip"
  printf '\377' | dd of="$TEST_ROOT/engine-wrong-hash.zip" bs=1 seek=$((FIXTURE_SIZE / 2)) conv=notrunc 2>/dev/null
  STUB_CURL_FILE="$TEST_ROOT/engine-wrong-hash.zip"
}

# engine_fixture_truncated: the first half of the fixture — rejected by the byte-size check.
engine_fixture_truncated() {
  head -c $((FIXTURE_SIZE / 2)) "$STUB_CURL_FILE" > "$TEST_ROOT/engine-truncated.zip"
  STUB_CURL_FILE="$TEST_ROOT/engine-truncated.zip"
}

# engine_prefetched PATH: the fixture the download stub would deliver, copied to PATH as an archive
# fetched on another machine, with the stub's fixture cleared — with PLANTUML_ARCHIVE pointing at
# PATH the installer must not reach for curl, and the stub refuses any call it gets.
engine_prefetched() {
  [ -n "${STUB_CURL_FILE:-}" ] || fail "engine_prefetched: no fixture to copy (run engine_fixture_setup first)"
  cp "$STUB_CURL_FILE" "$1" || fail "could not build the pre-fetched archive at $1"
  STUB_CURL_FILE=""
}

# assert_no_staged_engine: no staged archive and no hidden staging folder is left anywhere in the
# Herdr home (the engine folder itself, when the download succeeded, is not staged).
assert_no_staged_engine() {
  local found
  found=$(find "$HERDR_APP_HOME" \( -name '*.zip' -o -name '.plantuml-preview*' \) 2>/dev/null)
  [ -z "$found" ] || fail "expected no staged engine file in the Herdr home, found: $found"
}

# assert_no_engine_leftovers: after a failed download, no engine folder and no staged file at all.
assert_no_engine_leftovers() {
  assert_missing "$(engine_dir)"
  assert_no_staged_engine
}

# --- The logic module's engine records ----------------------------------------------------------
# The engine pins exist twice, by decision: the installer's bash records (what a real download is
# verified against) and the logic module's copy (pinned to the research notes on spec #18, section
# 4, by the logic suite's engine.test.mjs). The cases above swap the bash records for fixture
# values; the one that compares the shipped records (cases/pins.sh) takes the module's from here.

# logic_engine_record PLATFORM: LOGIC_VERSION, LOGIC_ASSET, LOGIC_BYTES and LOGIC_SHA become the
# logic module's pinned engine record for PLATFORM — ENGINE_VERSION and enginePlatform's record,
# printed by node, which imports the real module (the way its own tests do; it is never read as
# text). NODE_BIN is the caller's node that run.sh located before pinning the toolset.
logic_engine_record() {
  [ -n "$NODE_BIN" ] || fail "the suite needs node to read the logic module's engine records"
  local line
  line=$("$NODE_BIN" --input-type=module -e '
    const { pathToFileURL } = await import("node:url");
    const { ENGINE_VERSION, enginePlatform } = await import(pathToFileURL(process.argv[1]));
    const archive = enginePlatform(process.argv[2]);
    if (!archive.supported) { console.error(`the logic module has no pinned record for ${process.argv[2]}`); process.exit(1); }
    console.log([ENGINE_VERSION, archive.asset, archive.bytes, archive.sha256].join("|"));
  ' "$PLUGIN_DIR/mods/my-files/plantuml-preview-logic.js" "$1") || fail "node could not read the logic module's engine record for $1"
  IFS='|' read -r LOGIC_VERSION LOGIC_ASSET LOGIC_BYTES LOGIC_SHA <<< "$line"
}
