#!/usr/bin/env bash
# plantuml-preview (a plugin of ablinovsibset-spec/herdr-plugins): PlantUML previews in the Herdr
# desktop Files panel. The installer writes a marked block into the Files clone — the real hook: a
# Preview / Source toggle for the five PlantUML extensions and the preview branch of the content
# area — backed by the glue module (plantuml-preview.js: the engine call, the per-render folder
# inside the hidden .plantuml-preview folder in the Herdr home, the stacked SVGs at their natural
# size) and the pure logic module. A .puml, .plantuml, .pu, .iuml or .wsd file still opens
# as source; Preview renders its diagrams (errors included: a syntax error shows PlantUML's message
# with its line number, a render over 10 seconds stops, a missing engine says what to run, files on
# other machines say so, and Source is one click away).
#
# The machinery and the engine come with it: the Files clone and the layout clone
# (created only when missing, under the names files-drag uses), the layout's Files block pointed at
# the clone, and the pinned native PlantUML build downloaded, verified (byte size, then SHA-256) and
# unpacked into the engine folder. A failed or impossible download only warns: the preview falls
# back to a plantuml on PATH, and the marked agents-file note is written either way.
#
# Usage: install.sh [install|refresh|uninstall]
#   install    (default) Clone the stock Files mod and main layout through Herdr (only when missing),
#              point the layout's Files block at the clone, write the marked block and the sibling
#              modules into the clone, show the cloned layout, and download the native PlantUML
#              engine for the platform into <home>/plantuml-preview (install it from
#              $PLANTUML_ARCHIVE instead, when that is set) — skipped when the unpacked version
#              already matches the pinned one (idempotent; files-drag's patch in the same
#              clone is left untouched; a failed download only warns)
#   refresh    Re-apply the marked block and the sibling modules onto the current Files clone after
#              validating the anchors (files-drag's patch in it untouched; a stale standalone clone
#              is re-created from the current stock Files mod; the engine is downloaded again only
#              when the pinned version differs)
#   uninstall  Remove the marked block, the sibling modules and the note. Beside files-drag the clone
#              and the layout stay; standalone the Files block returns to the stock mod, the clone is
#              removed, and the engine folder is deleted when present
#   --help     show this help
# Works with HERDR_APP_HOME when set, otherwise ~/.config/herdr-app. Bash 3.2 + BSD awk/grep/sed only;
# the engine step additionally needs curl, shasum and unzip (a missing one only skips the download,
# with a warning) — curl only when downloading: with PLANTUML_ARCHIVE=<file> the engine is installed
# from that pre-fetched archive instead, checked against the same pinned size and SHA-256 (the file
# itself is never moved or deleted); refresh honors it the same way.

set -u

# --- Rollback state ----------------------------------------------------------------------------
# What this run has changed in the Herdr home so far. Set right BEFORE each change, so a failure in
# the middle of a change still restores a sane state. Herdr keeps working on the last working version.
CREATED_MOD=0        # this run cloned mods/my-files
CREATED_LAYOUT=0     # this run cloned layouts/my-layout.json
PATCHED_MOD=0        # this run replaced mods/my-files/main.js (backup: $WORK_DIR/mod-main.js.bak)
PATCHED_LAYOUT=0     # this run replaced layouts/my-layout.json (backup: $WORK_DIR/my-layout.json.bak)
CREATED_MODULES=""   # the sibling modules this run wrote into the clone — their names, space separated
PATCHED_MODULES=""   # the sibling modules this run overwrote (the rollback puts back $WORK_DIR/<name>.bak)
TEMP_FILE=""         # a hidden temporary file in the Herdr home on its way onto a target (replace_file)
HOME_STAGING=""      # engine install: the hidden unpacked engine in the home on its way onto $ENGINE_DIR
KEEP_WORK_DIR=0      # a rollback could not restore a backup: keep $WORK_DIR (and the backup) for the person
SHOWN_BEFORE=""      # the layout Herdr showed before this run
SHOWN_CHANGED=0      # this run switched the shown layout (layout.clone switches too)
CLONE_ASIDE=""       # uninstall: the clone folder moved to mods/.my-files.$$.old (deleted for real on success)
ENGINE_ASIDE=""      # uninstall: the engine folder moved aside (deleted for real on success)
REFRESH_STASH=""     # refresh: the stale clone moved to mods-old/ (rollback moves it back; kept on success)
REMOVED_MODULES=""   # uninstall: the sibling modules this run deleted (copies at $WORK_DIR/<name>.removed)
REMOVED_LAYOUT_REF=0 # uninstall: this run returned the Files block to the stock mod (backup as PATCHED_LAYOUT)
NOTE_CHANGED=0       # this run appended the note to AGENTS.local.md, or uninstall removed the block

# replace_file SRC DST: put SRC (computed and verified in $WORK_DIR) at DST without ever showing Herdr
# a half-written DST: SRC is moved to a hidden temporary file next to DST (Herdr ignores hidden files; a
# move from the temporary directory may be a copy on another volume), which is then renamed onto DST.
# The temporary file is tracked in TEMP_FILE, so a rollback (or an interrupt) removes it.
replace_file() {
  TEMP_FILE="${2%/*}/.${2##*/}.$$.tmp"
  mv "$1" "$TEMP_FILE" && mv -f "$TEMP_FILE" "$2" || return 1
  TEMP_FILE=""
}

# rollback: best-effort restore of everything this run changed; never fails itself.
rollback() {
  local name
  # The change flags above, one zero each; the list-shaped ones count as their emptiness below.
  [ "$CREATED_MOD$CREATED_LAYOUT$PATCHED_MOD$PATCHED_LAYOUT$SHOWN_CHANGED$REMOVED_LAYOUT_REF$NOTE_CHANGED" = "0000000" ] \
    && [ -z "$CREATED_MODULES$PATCHED_MODULES$REMOVED_MODULES$CLONE_ASIDE$ENGINE_ASIDE$REFRESH_STASH$TEMP_FILE" ] && return 0
  echo "rolling back: restoring $HERDR_HOME to the state before this run" >&2
  if [ "$SHOWN_CHANGED" = 1 ]; then
    if [ -z "$SHOWN_BEFORE" ]; then
      echo "rollback: the layout shown before this run is unknown; check 'herdr-app status' and switch if needed" >&2
    elif [ "$SHOWN_BEFORE" != "$CLONE_LAYOUT_NAME" ] && ! herdr-app 'do' layout.switch "{\"name\":\"$SHOWN_BEFORE\"}" >/dev/null 2>&1; then
      echo "rollback: could not show layout $SHOWN_BEFORE again; run: herdr-app do layout.switch '{\"name\":\"$SHOWN_BEFORE\"}'" >&2
    fi
  fi
  if [ -n "$CLONE_ASIDE" ]; then
    rm -rf "$CLONE_MOD_DIR"
    mv "$CLONE_ASIDE" "$CLONE_MOD_DIR" || echo "rollback: the clone is kept at $CLONE_ASIDE; move it back to $CLONE_MOD_DIR" >&2
  fi
  if [ -n "$ENGINE_ASIDE" ]; then
    mv "$ENGINE_ASIDE" "$ENGINE_DIR" || echo "rollback: the engine folder is kept at $ENGINE_ASIDE; move it back to $ENGINE_DIR" >&2
  fi
  if [ "$CREATED_LAYOUT" = 1 ]; then
    rm -rf "$CLONE_LAYOUT"
  elif [ "$PATCHED_LAYOUT" = 1 ] || [ "$REMOVED_LAYOUT_REF" = 1 ]; then
    if ! replace_file "$WORK_DIR/my-layout.json.bak" "$CLONE_LAYOUT"; then
      KEEP_WORK_DIR=1
      echo "rollback: could not restore $CLONE_LAYOUT, the backup is kept at $WORK_DIR/my-layout.json.bak" >&2
    fi
  fi
  if [ -n "$REFRESH_STASH" ]; then
    rm -rf "$CLONE_MOD_DIR"
    if mv "$REFRESH_STASH" "$CLONE_MOD_DIR"; then
      # The previous clone is back whole, its own sibling modules included. The modules this run
      # created or overwrote belonged to the re-created clone that was just deleted: undoing them
      # here would delete them from the restored clone, where they may have been all along.
      CREATED_MODULES="" PATCHED_MODULES=""
    else
      echo "rollback: the previous clone is kept at $REFRESH_STASH; move it back to $CLONE_MOD_DIR" >&2
    fi
  elif [ "$CREATED_MOD" = 1 ]; then
    rm -rf "$CLONE_MOD_DIR"
  elif [ "$PATCHED_MOD" = 1 ]; then
    if ! replace_file "$WORK_DIR/mod-main.js.bak" "$CLONE_MOD_JS"; then
      KEEP_WORK_DIR=1
      echo "rollback: could not restore $CLONE_MOD_JS, the backup is kept at $WORK_DIR/mod-main.js.bak" >&2
    fi
  fi
  for name in $CREATED_MODULES; do rm -f "$CLONE_MOD_DIR/$name"; done
  for name in $PATCHED_MODULES; do
    replace_file "$WORK_DIR/$name.bak" "$CLONE_MOD_DIR/$name" || {
      KEEP_WORK_DIR=1
      echo "rollback: could not restore $CLONE_MOD_DIR/$name, the backup is kept at $WORK_DIR/$name.bak" >&2
    }
  done
  for name in $REMOVED_MODULES; do
    cp "$WORK_DIR/$name.removed" "$CLONE_MOD_DIR/$name" || {
      KEEP_WORK_DIR=1
      echo "rollback: could not restore $CLONE_MOD_DIR/$name, the copy is kept at $WORK_DIR/$name.removed" >&2
    }
  done
  if [ "$NOTE_CHANGED" = 1 ]; then
    if ! replace_file "$WORK_DIR/AGENTS.local.md.bak" "$NOTES_FILE"; then
      KEEP_WORK_DIR=1
      echo "rollback: could not restore $NOTES_FILE, the backup is kept at $WORK_DIR/AGENTS.local.md.bak" >&2
    fi
  fi
  [ -z "$TEMP_FILE" ] || rm -f "$TEMP_FILE"
  return 0
}

# forget_changes: the mode worked and was verified by Herdr; from here on a failure must not undo it
# (e.g. a note that cannot be written). What uninstall set aside is deleted for real now; refresh's
# stash under mods-old/ stays (the person's previous clone, outside the folders Herdr scans).
forget_changes() {
  CREATED_MOD=0 CREATED_LAYOUT=0 PATCHED_MOD=0 PATCHED_LAYOUT=0 TEMP_FILE="" SHOWN_CHANGED=0
  CREATED_MODULES="" PATCHED_MODULES="" REMOVED_MODULES=""
  REMOVED_LAYOUT_REF=0 NOTE_CHANGED=0
  [ -z "$CLONE_ASIDE" ] || rm -rf "$CLONE_ASIDE"
  [ -z "$ENGINE_ASIDE" ] || rm -rf "$ENGINE_ASIDE"
  CLONE_ASIDE="" ENGINE_ASIDE="" REFRESH_STASH=""
}

# fail MESSAGE...: report and exit 1, after restoring everything this run had changed.
fail() {
  printf 'install.sh: error: %s\n' "$*" >&2
  rollback
  exit 1
}

case "${1:-}" in
  install | "") MODE=install ;;
  refresh) MODE=refresh ;;
  uninstall) MODE=uninstall ;;
  -h | --help | help)
    cat <<'EOF'
Usage: install.sh [install|refresh|uninstall]

  install    (default) Clone the stock Herdr Files mod and main layout through Herdr (only when
            missing, under the names files-drag uses), point the layout's Files block at the clone,
            write the plugin's hook and its two sibling modules into the clone, show the cloned
            layout, and download the pinned native PlantUML 1.2026.10 engine for the platform
            (macOS arm64, Linux x86_64, Linux aarch64) into the engine folder
            <home>/plantuml-preview — verified by byte size and SHA-256 before it is unpacked,
            verified by its version command after. Skipped when the unpacked engine already
            matches the pinned version. A failed download, a failed check or an unsupported
            platform (Intel macOS included) never fails the install: a warning names the reason
            and the fallback — a plantuml on PATH, or re-running install with a network.
            Idempotent: re-running it changes nothing when everything is already in place, and
            files-drag's patch in the same clone is left untouched. The preview is switched on:
            .puml, .plantuml, .pu, .iuml and .wsd files get a Preview / Source toggle; a file
            still opens as source until Preview is clicked.
  uninstall  Remove the hook (the import line and the three marked regions), the sibling modules
            and the note. Beside files-drag the clone and the layout stay. Standalone the Files
            block returns to the stock mod, the clone is removed, and the engine folder is deleted
            when present.
  refresh    Re-apply the hook (the import line and the three marked regions) and the sibling
            modules onto the current Files clone after validating its anchors — files-drag's patch
            in it is left byte for byte, and the layout clone is not touched. A stale standalone
            clone (the anchors gone, no other plugin's block) is re-created from the current stock
            Files mod, the previous clone kept under mods-old/. The engine is downloaded again
            only when the pinned version differs from the unpacked one.

Home: $HERDR_APP_HOME or ~/.config/herdr-app

PLANTUML_ARCHIVE=<file>
          Install the engine from that pre-fetched archive instead of downloading it: byte size
          and SHA-256 are checked against the same pinned record before anything is unpacked,
          curl is not needed, and the archive file itself is never moved or deleted. Honored by
          refresh the same way; ignored when the unpacked engine already matches the pinned
          version.
EOF
    exit 0 ;;
  *)
    echo "install.sh: unexpected argument '$1' (expected install, refresh or uninstall)" >&2
    echo "Usage: install.sh [install|refresh|uninstall]" >&2
    exit 2 ;;
esac
if [ $# -gt 1 ]; then
  echo "install.sh: unexpected argument '$2' (only one mode, install, refresh or uninstall, is accepted)" >&2
  echo "Usage: install.sh [install|refresh|uninstall]" >&2
  exit 2
fi

# --- Where things live -------------------------------------------------------------------------

# This script's own directory, wherever it was started from (the TUI runs it with the plugin root as its
# working directory, a person from anywhere). The note and the re-clone instruction name it.
SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd) || fail "cannot tell where this script is ($0)"
export SCRIPT_DIR

# Herdr home: HERDR_APP_HOME when set (made absolute, the script may run from any directory),
# otherwise Herdr desktop's default.
if [ -n "${HERDR_APP_HOME:-}" ]; then HERDR_HOME="$HERDR_APP_HOME"; else HERDR_HOME="${HOME:-}/.config/herdr-app"; fi
case "$HERDR_HOME" in
  /*) ;;
  *) HERDR_HOME=$(cd "$HERDR_HOME" 2>/dev/null && pwd) || HERDR_HOME="$PWD/$HERDR_HOME" ;;
esac

command -v herdr-app > /dev/null 2>&1 || fail "herdr-app is not on PATH: install Herdr desktop (0.1.21 or newer — the version whose Files mod carries the anchors this script patches) or add it to PATH"
[ -d "$HERDR_HOME" ] || fail "Herdr home $HERDR_HOME does not exist (HERDR_APP_HOME): start Herdr desktop once, or point HERDR_APP_HOME at its home"

# --- What gets patched -------------------------------------------------------------------------

STOCK_MOD_DIR="$HERDR_HOME/mods/files"
STOCK_MOD_JS="$STOCK_MOD_DIR/main.js"
STOCK_LAYOUT="$HERDR_HOME/layouts/main.json"
CLONE_MOD_NAME=my-files
CLONE_MOD_DIR="$HERDR_HOME/mods/$CLONE_MOD_NAME"
CLONE_MOD_JS="$CLONE_MOD_DIR/main.js"
CLONE_LAYOUT_NAME=my-layout
CLONE_LAYOUT="$HERDR_HOME/layouts/$CLONE_LAYOUT_NAME.json"
NOTES_FILE="$HERDR_HOME/AGENTS.local.md"
ENGINE_DIR="$HERDR_HOME/plantuml-preview" # the engine this install downloads here (outside mods/)
PLUGIN_MODULE_DIR="$SCRIPT_DIR/mods/my-files" # the sources of the sibling modules, shipped with the plugin
GLUE_NAME=plantuml-preview.js       # the two sibling modules, written into the clone next to its main.js
LOGIC_NAME=plantuml-preview-logic.js
MODULE_NAMES=("$GLUE_NAME" "$LOGIC_NAME") # both, in the order every step takes them: checked, staged, written, backed up, removed

# --- The engine (downloaded at install) ---------------------------------------------------------
# The pinned native PlantUML build (research notes on spec #18, section 4): no Java, no Graphviz,
# no Homebrew. The version, the byte sizes and the SHA-256 values are pinned — GitHub Releases
# downloads can arrive truncated, so a mismatch is a failed download, never a corrupt release.
# The logic module (mods/my-files/plantuml-preview-logic.js) carries the same records for its node
# tests; the installer suite's tests/cases/pins.sh fails when the two copies differ — a version
# bump changes both.
PLANTUML_VERSION=1.2026.10
# One record per supported platform: <asset>|<bytes>|<sha256>|<executable inside the archive>.
PIN_macos_arm64='native-plantuml-macos-arm64-1.2026.10.zip|53860643|2048ee3fcaa99e43db4ff5e242b06ee9c0346c047f4649eec61fcf6f68b72372|plantuml'
PIN_linux_amd64='native-plantuml-linux-amd64-1.2026.10.zip|51097266|ff48ceb0e2c01d80fa96f09d44c84c00f9b8625f711ccc64cd34de57742ba801|plantuml'
PIN_linux_arm64='native-plantuml-linux-arm64-1.2026.10.zip|49547067|ea47dd16801b249cf27a641acae507eae9398fcaa1794d94095f2da2c7ffc48a|plantuml'
# Test seam: the suite builds fixture archives and points PLANTUML_PINS_FILE at a file with the
# same three assignments (the fixture's real size and SHA-256, computed with the real shasum).
# Never set it by hand — the shipped values above are the verified ones.
if [ -n "${PLANTUML_PINS_FILE:-}" ] && [ -f "$PLANTUML_PINS_FILE" ]; then
  # shellcheck disable=SC1090  # the seam is a test-written file by design
  . "$PLANTUML_PINS_FILE"
fi

# The three whole-line anchors of the stock Files mod this plugin patches after (Herdr desktop
# 0.1.21; none of them is files-drag's anchor, so the two patches do not collide). They are matched
# as whole lines against the clone that is actually there — never against the stock source alone —
# before anything is written.
export ANCHOR_SHOW='  show(path, cx) {'
export ANCHOR_HEADER='        .child(div().flex_1().min_w(0).truncate().text_right().text_size(bare ? 12.5 : 12).text_color(t.dim).child(this.file ?? this.root?.split(/[\\/]/).pop() ?? "")))'
export ANCHOR_CONTENT='      .when(Boolean(this.file), el => el.child(this.code'

# The hook's glue module is a sibling of the clone's main.js and must be imported by it (space-folder
# patches its stock import the same way). The anchor is the stock Files mod's herdr import line; the
# insert goes right after it, as its own whole line, and strip removes it exactly.
export ANCHOR_IMPORT='import { spaces, panes, focused, exec, readTextFile, watchFolder, theme, settings, window, props } from "herdr";'
export MOD_INSERT_IMPORT='import { previewBody, previewForget, previewIsPlantUml, previewShown, previewToggleRow } from "./plantuml-preview.js";'
# The four mod anchors in one list, in the order they are always checked: the hook's import anchor
# first, then the three the marked block follows.
MOD_ANCHORS=("$ANCHOR_IMPORT" "$ANCHOR_SHOW" "$ANCHOR_HEADER" "$ANCHOR_CONTENT")

# How files-drag's patch shows in the clone: the line its installer inserts. This installer never
# runs another one, but it reads the clone to tell its neighbor's patch from its own — while the
# clone carries files-drag's line, uninstall and a stale refresh leave the clone alone. The other
# direction of this contract is files-drag's NEIGHBOR_PREVIEW_MARKER, our BLOCK_START.
DRAG_MARKER='.drag_paths('

# The hook's three lines — the content that goes between the marker pairs (the block is a thin hook:
# every decision it makes is a call into the glue module). Their exact syntax is pinned to the stock
# 0.1.21 mod. The show hook is the first statement of the method body, so it runs on every call —
# another file, the tree (`show(null)`), a context switch — before anything is read: the preview
# state resets with the file, and a read that completes late cannot reset a preview started after it.
# The header hook continues the outer v_flex chain right after the header row: the header's own chain
# is closed by the anchor line, so the toggle renders as a right-aligned row directly under it. The
# content hook stands between the stock condition and the stock ternary's question mark: it discards
# that condition (`&& 0 ||` — a comma would split the arguments of `child`, which takes one child),
# shows the preview body while a preview is shown, and otherwise hands the stock condition back, so
# the stock ternary that follows runs literally in Source and never in Preview.
export HOOK_SHOW='    previewForget(this);'
export HOOK_HEADER='        .when(previewIsPlantUml(this), el => el.child(previewToggleRow(this, t, bare)))'
export HOOK_CONTENT='        && 0 || previewShown(this) ? previewBody(this, t) : this.code'

# The plugin's marked block: every region is delimited by these two exact lines (the contract
# files-drag looks for), right after its anchor and indented like the hook line it wraps — INDENT4
# for the statement that opens show's body (its anchor line is indented two), INDENT8 for the
# header's continuation line, INDENT6 for the content branch's continuation anchor.
export BLOCK_START='// plantuml-preview: start'
export BLOCK_END='// plantuml-preview: end'
export BLOCK_INDENT4_START='    // plantuml-preview: start'
export BLOCK_INDENT4_END='    // plantuml-preview: end'
export BLOCK_INDENT8_START='        // plantuml-preview: start'
export BLOCK_INDENT8_END='        // plantuml-preview: end'
export BLOCK_INDENT6_START='      // plantuml-preview: start'
export BLOCK_INDENT6_END='      // plantuml-preview: end'

# The Files block of the stock main layout keeps its id ("files") and only points at the mod clone.
export LAYOUT_ANCHOR='"mod": "files"'
export LAYOUT_REPLACEMENT='"mod": "my-files"'

# The marked block in the agent notes (the note's own markers, written by write_note below).
export NOTE_START='<!-- plantuml-preview start -->'
export NOTE_END='<!-- plantuml-preview end -->'

# Scratch space for Herdr output, patched files and backups: outside the Herdr home, which Herdr watches.
WORK_DIR=$(mktemp -d "${TMPDIR:-/tmp}/herdr-plantuml-preview.XXXXXX") || fail "cannot create a temporary directory"
trap '[ "$KEEP_WORK_DIR" = 1 ] || rm -rf "$WORK_DIR"; [ -z "$HOME_STAGING" ] || rm -rf "$HOME_STAGING"' EXIT
# An interrupt (Ctrl-C, SIGTERM, a closed terminal) rolls back like a failure: Herdr keeps the last working version.
trap 'fail "interrupted, rolling back"' INT TERM HUP

# --- Herdr's CLI -------------------------------------------------------------------------------

# run_herdr ARGS...: run a Herdr CLI command; stdout → $WORK_DIR/out, stderr → $WORK_DIR/err,
# the exit code → HERDR_RC.
run_herdr() { herdr-app "$@" >"$WORK_DIR/out" 2>"$WORK_DIR/err"; HERDR_RC=$?; }

# oneline FILE: the file's text with line breaks folded to spaces (for messages).
oneline() { tr '\n' ' ' < "$1" 2>/dev/null; }

# no_window_error RC: true when a Herdr command that needs the window failed because there is none
# (exit 2, or Herdr's own message on stderr).
no_window_error() { [ "$1" -eq 2 ] || grep -qF 'no Herdr window' "$WORK_DIR/err" 2>/dev/null; }

# herdr_do COMMAND JSON: `herdr-app do COMMAND JSON`, which needs Herdr's window: refuse when there is
# none. Otherwise HERDR_RC holds the exit code for the caller's own failure message.
herdr_do() {
  run_herdr 'do' "$1" "$2"
  if no_window_error "$HERDR_RC"; then
    fail "no Herdr window is running for $HERDR_HOME (herdr-app do $1 exited $HERDR_RC): open Herdr and re-run"
  fi
}

# herdr_status: `herdr-app status` (it needs the window too): refuse when there is none. The output is
# in $WORK_DIR/out, the exit code in HERDR_RC.
herdr_status() {
  run_herdr status
  if no_window_error "$HERDR_RC"; then
    fail "Herdr's status failed: no Herdr window is running for $HERDR_HOME, open Herdr and re-run ($(oneline "$WORK_DIR/err"))"
  fi
}

# herdr_clone mod|layout FROM TO: let Herdr itself create the clone (asset paths, provenance, clicks).
herdr_clone() {
  herdr_do "$1.clone" "{\"name\":\"$2\",\"as\":\"$3\"}"
  [ "$HERDR_RC" -eq 0 ] || fail "Herdr could not clone $2 as $3 (herdr-app do $1.clone exited $HERDR_RC): $(oneline "$WORK_DIR/out") $(oneline "$WORK_DIR/err")"
}

# check_mod: Herdr's own mod check. Judged by the exit code only: a WARN line on stderr is normal.
check_mod() {
  run_herdr check "$CLONE_MOD_DIR"
  cat "$WORK_DIR/out"
  [ "$HERDR_RC" -eq 0 ] || fail "Herdr's check of $CLONE_MOD_DIR failed (herdr-app check exited $HERDR_RC): $(oneline "$WORK_DIR/out") $(oneline "$WORK_DIR/err"). To rebuild the clone from the current stock mod: bash \"$SCRIPT_DIR/install.sh\" refresh"
}

# show_status: print Herdr's status; a failing status is a failing install.
show_status() {
  herdr_status
  [ "$HERDR_RC" -eq 0 ] || fail "Herdr's status failed (herdr-app status exited $HERDR_RC): $(oneline "$WORK_DIR/out") $(oneline "$WORK_DIR/err")"
  cat "$WORK_DIR/out"
}

# pre_flight: Herdr's clone and switch commands talk to its window; refuse before touching anything
# when there is none. Also remembers the layout shown before this run (for a rollback).
pre_flight() {
  herdr_status
  [ "$HERDR_RC" -eq 0 ] || fail "cannot talk to Herdr (herdr-app status exited $HERDR_RC): $(oneline "$WORK_DIR/out") $(oneline "$WORK_DIR/err")"
  SHOWN_BEFORE=$(layout_in_status "$WORK_DIR/out")
}

# layout_in_status FILE: the value of "layout" in a `herdr-app status` output file (pretty or compact JSON).
layout_in_status() {
  grep -oE '"layout":[[:space:]]*"[^"]*"' "$1" 2>/dev/null | head -n 1 | sed -E 's/^"layout":[[:space:]]*"([^"]*)"$/\1/'
}

# ensure_layout_shown: this run created or patched a clone, so Herdr must show the layout clone.
# layout.clone already switches; anything else needs layout.switch.
ensure_layout_shown() {
  herdr_status
  [ "$HERDR_RC" -eq 0 ] || fail "cannot tell which layout Herdr shows (herdr-app status exited $HERDR_RC): $(oneline "$WORK_DIR/err")"
  [ "$(layout_in_status "$WORK_DIR/out")" = "$CLONE_LAYOUT_NAME" ] && return 0
  SHOWN_CHANGED=1
  herdr_do layout.switch "{\"name\":\"$CLONE_LAYOUT_NAME\"}"
  [ "$HERDR_RC" -eq 0 ] || fail "Herdr could not show layout $CLONE_LAYOUT_NAME (herdr-app do layout.switch exited $HERDR_RC): $(oneline "$WORK_DIR/out") $(oneline "$WORK_DIR/err")"
  echo "layout $CLONE_LAYOUT_NAME is now shown"
}

# --- The edits ---------------------------------------------------------------------------------

# count_lines_with TEXT FILE: number of lines of FILE containing the fixed string TEXT (0 when none
# or FILE cannot be read).
count_lines_with() {
  local n
  n=$(grep -cF -- "$1" "$2" 2>/dev/null) || n=0
  printf '%s\n' "${n:-0}"
}

# count_whole_lines TEXT FILE: number of lines of FILE that are exactly TEXT (leading and trailing
# whitespace included — the anchors are whole-line anchors).
count_whole_lines() {
  local n
  n=$(grep -xFc -- "$1" "$2" 2>/dev/null) || n=0
  printf '%s\n' "${n:-0}"
}

# refuse_ambiguous_anchor N FILE TEXT NOTHING: an anchor counted N times on more than one line of
# FILE is refused — the edit would not be unique, "Nothing was <NOTHING>". (Called where the count
# is already in hand, never inside a command substitution: a fail there cannot exit this script.)
refuse_ambiguous_anchor() {
  [ "$1" -le 1 ] || fail "anchor found $1 times in $2 ($3): refusing to patch, the edit would not be unique. $4"
}

# require_anchor COUNT_FN FILE TEXT MISSING: the anchor TEXT must be on exactly one line of FILE,
# counted by COUNT_FN — count_whole_lines for a mod (the anchors are whole-line anchors),
# count_lines_with for the stock layout, which is pretty-printed and matched as a substring. None →
# MISSING, the caller's message: what a missing anchor means for that file and the way out; more
# than one → refused. Always before anything is written.
require_anchor() {
  local n
  n=$("$1" "$3" "$2")
  refuse_ambiguous_anchor "$n" "$2" "$3" "Nothing was patched"
  [ "$n" -eq 1 ] || fail "$4"
}

# stock_anchor_missing FILE TEXT / clone_anchor_missing FILE TEXT: the messages of a missing anchor.
# In a stock file it means Herdr changed under this script; in a clone that the clone is stale —
# made by an older Herdr — and refresh rebuilds it.
stock_anchor_missing() {
  printf "anchor not found in %s (%s): Herdr's stock file changed, this script needs a new anchor. Nothing was patched" "$1" "$2"
}
clone_anchor_missing() {
  printf 'anchor not found in %s (%s): the clone is stale — Herdr was updated after mods/%s was made. To rebuild the clone from the current stock Files mod and re-apply this patch: bash "%s" refresh. Nothing was patched' "$1" "$2" "$CLONE_MOD_NAME" "$SCRIPT_DIR/install.sh"
}

# require_stock_anchor TEXT FILE: TEXT on exactly one whole line of the stock FILE (a mod), or the
# script refuses before creating anything.
require_stock_anchor() {
  [ -f "$2" ] || fail "$2 not found: it is the stock file this script patches a clone of"
  require_anchor count_whole_lines "$2" "$1" "$(stock_anchor_missing "$2" "$1")"
}

# require_stock_layout_anchor TEXT FILE: the layout anchor is matched as a substring (the stock
# layout is pretty-printed; the anchor line is indented), on exactly one line.
require_stock_layout_anchor() {
  [ -f "$2" ] || fail "$2 not found: it is the stock file this script patches a clone of"
  require_anchor count_lines_with "$2" "$1" "$(stock_anchor_missing "$2" "$1")"
}

# require_clone_anchor TEXT FILE: TEXT on exactly one line of the CLONE FILE. A clone without the
# anchors it was cloned from is stale (Herdr was updated since it was made): the message names the
# command that rebuilds it, and nothing is written.
require_clone_anchor() {
  [ -f "$2" ] || fail "$2 not found: it is the clone this script patches"
  require_anchor count_whole_lines "$2" "$1" "$(clone_anchor_missing "$2" "$1")"
}

# patch_mod SRC DST: DST is SRC with the hook's import line after the stock herdr import and the
# marked block — one hook line between its marker pair — after each of the three anchors.
patch_mod() {
  awk '
    $0 == ENVIRON["ANCHOR_IMPORT"] { print; print ENVIRON["MOD_INSERT_IMPORT"]; next }
    $0 == ENVIRON["ANCHOR_SHOW"] { print; print ENVIRON["BLOCK_INDENT4_START"]; print ENVIRON["HOOK_SHOW"]; print ENVIRON["BLOCK_INDENT4_END"]; next }
    $0 == ENVIRON["ANCHOR_HEADER"] { print; print ENVIRON["BLOCK_INDENT8_START"]; print ENVIRON["HOOK_HEADER"]; print ENVIRON["BLOCK_INDENT8_END"]; next }
    $0 == ENVIRON["ANCHOR_CONTENT"] { print; print ENVIRON["BLOCK_INDENT6_START"]; print ENVIRON["HOOK_CONTENT"]; print ENVIRON["BLOCK_INDENT6_END"]; next }
    { print }' "$1" > "$2"
}

# strip_mod SRC DST: DST is SRC without the plugin's marked regions (each from a start line to the
# next end line, both inclusive, any indentation) and without the hook's import line — everything
# else, files-drag's patch included, is kept byte for byte.
strip_mod() {
  awk '
    $0 == ENVIRON["MOD_INSERT_IMPORT"] { next }
    {
      t = $0
      gsub(/^[ \t]+/, "", t)
      gsub(/[ \t]+$/, "", t)
      if (t == ENVIRON["BLOCK_START"]) { skipping = 1; next }
      if (skipping && t == ENVIRON["BLOCK_END"]) { skipping = 0; next }
      if (skipping) next
      print
    }' "$1" > "$2"
}

# patch_layout SRC DST: DST is SRC with the Files block's "mod" pointed at the clone.
patch_layout() {
  awk '{
    i = index($0, ENVIRON["LAYOUT_ANCHOR"])
    if (i) $0 = substr($0, 1, i - 1) ENVIRON["LAYOUT_REPLACEMENT"] substr($0, i + length(ENVIRON["LAYOUT_ANCHOR"]))
    print
  }' "$1" > "$2"
}

# unpatch_layout SRC DST: the reverse (uninstall: the Files block points at the stock mod again).
unpatch_layout() {
  awk '{
    i = index($0, ENVIRON["LAYOUT_REPLACEMENT"])
    if (i) $0 = substr($0, 1, i - 1) ENVIRON["LAYOUT_ANCHOR"] substr($0, i + length(ENVIRON["LAYOUT_REPLACEMENT"]))
    print
  }' "$1" > "$2"
}

# verify_patched_mod FILE: the computed edit is exactly what was intended.
verify_patched_mod() {
  [ "$(count_whole_lines "$MOD_INSERT_IMPORT" "$1")" -eq 1 ] || fail "internal error: the hook's import line is not exactly once in the patched mod, nothing was written"
  [ "$(count_lines_with "$BLOCK_START" "$1")" -eq 3 ] || fail "internal error: the marked block does not start 3 times in the patched mod, nothing was written"
  [ "$(count_lines_with "$BLOCK_END" "$1")" -eq 3 ] || fail "internal error: the marked block does not end 3 times in the patched mod, nothing was written"
  [ "$(count_whole_lines "$HOOK_SHOW" "$1")" -eq 1 ] || fail "internal error: the show hook line is not exactly once in the patched mod, nothing was written"
  [ "$(count_whole_lines "$HOOK_HEADER" "$1")" -eq 1 ] || fail "internal error: the header hook line is not exactly once in the patched mod, nothing was written"
  [ "$(count_whole_lines "$HOOK_CONTENT" "$1")" -eq 1 ] || fail "internal error: the content hook line is not exactly once in the patched mod, nothing was written"
  [ "$(count_whole_lines "$ANCHOR_SHOW" "$1")" -eq 1 ] || fail "internal error: the show anchor is not unique in the patched mod, nothing was written"
  [ "$(count_whole_lines "$ANCHOR_HEADER" "$1")" -eq 1 ] || fail "internal error: the header anchor is not unique in the patched mod, nothing was written"
  [ "$(count_whole_lines "$ANCHOR_CONTENT" "$1")" -eq 1 ] || fail "internal error: the content anchor is not unique in the patched mod, nothing was written"
}

# verify_stripped_mod SRC FILE: the computed strip removed every region, the import line, and
# changed nothing else.
verify_stripped_mod() {
  [ "$(count_whole_lines "$BLOCK_START" "$2")" -eq 0 ] || fail "internal error: the marked block is still in the stripped mod, nothing was written"
  [ "$(count_whole_lines "$BLOCK_END" "$2")" -eq 0 ] || fail "internal error: the marked block is still in the stripped mod, nothing was written"
  [ "$(count_whole_lines "$MOD_INSERT_IMPORT" "$2")" -eq 0 ] || fail "internal error: the hook's import line is still in the stripped mod, nothing was written"
  [ "$(count_lines_with "$DRAG_MARKER" "$1")" -eq "$(count_lines_with "$DRAG_MARKER" "$2")" ] || fail "internal error: the stripped mod lost a line of another plugin's patch, nothing was written"
}

verify_patched_layout() {
  [ "$(count_lines_with "$LAYOUT_ANCHOR" "$1")" -eq 0 ] || fail "internal error: the stock mod reference is still in the patched layout, nothing was written"
  [ "$(count_lines_with "$LAYOUT_REPLACEMENT" "$1")" -eq 1 ] || fail "internal error: the mod clone reference is not unique in the patched layout, nothing was written"
}

verify_unpatched_layout() {
  [ "$(count_lines_with "$LAYOUT_REPLACEMENT" "$1")" -eq 0 ] || fail "internal error: the mod clone reference is still in the reverted layout, nothing was written"
  [ "$(count_lines_with "$LAYOUT_ANCHOR" "$1")" -eq 1 ] || fail "internal error: the stock mod reference is not unique in the reverted layout, nothing was written"
}

# block_state FILE: the plugin's traces in the clone FILE, counted — BLOCK_STARTS, BLOCK_ENDS and
# BLOCK_IMPORTS (the marker lines and the hook's import line). 3, 3 and 1 when the block is whole,
# all 0 when the clone carries none of it, anything else a hand edit.
block_state() {
  BLOCK_STARTS=$(count_lines_with "$BLOCK_START" "$1")
  BLOCK_ENDS=$(count_lines_with "$BLOCK_END" "$1")
  BLOCK_IMPORTS=$(count_whole_lines "$MOD_INSERT_IMPORT" "$1")
}

# require_plugin_modules MODE: the plugin must be complete — both sibling modules in its folder —
# before anything is written into the Herdr home (MODE names the run in the message).
require_plugin_modules() {
  local name role
  for name in "${MODULE_NAMES[@]}"; do
    [ -f "$PLUGIN_MODULE_DIR/$name" ] && continue
    [ "$name" = "$GLUE_NAME" ] && role=glue || role=logic
    fail "the plugin is incomplete: $PLUGIN_MODULE_DIR/$name is missing (the $role module this $1 writes into the clone)"
  done
}

# clone_modules present|missing: the sibling modules the clone has (present) or lacks (missing) —
# their names, space separated, in the plugin's order. The one scan behind install's missing_modules
# and uninstall's doomed_modules. Read-only — it sets no rollback state, so it is safe inside a
# command substitution.
clone_modules() {
  local name have
  for name in "${MODULE_NAMES[@]}"; do
    [ -f "$CLONE_MOD_DIR/$name" ] && have=present || have=missing
    [ "$have" = "$1" ] && printf ' %s' "$name"
  done
}

# stage_modules NAME...: copy the plugin's sibling modules into $WORK_DIR, ready to be written.
stage_modules() {
  local name
  for name in "$@"; do
    cp "$PLUGIN_MODULE_DIR/$name" "$WORK_DIR/$name" || fail "could not stage $name"
  done
}

# write_modules NAME...: put the staged sibling modules into the clone. Each is recorded as created
# or overwritten BEFORE its write, so a rollback also undoes a write that failed half way.
write_modules() {
  local name
  for name in "$@"; do
    if [ -f "$CLONE_MOD_DIR/$name" ]; then PATCHED_MODULES="$PATCHED_MODULES $name"; else CREATED_MODULES="$CREATED_MODULES $name"; fi
    replace_file "$WORK_DIR/$name" "$CLONE_MOD_DIR/$name" || fail "could not write $CLONE_MOD_DIR/$name"
  done
}

# backup_modules NAME...: copy the modules the clone already has to $WORK_DIR/<name>.bak, from where
# the rollback of an overwritten module (PATCHED_MODULES) puts them back. Called before anything is
# replaced, like every other backup of a run: a module write_modules overwrites must be backed up.
backup_modules() {
  local name
  for name in "$@"; do
    [ -f "$CLONE_MOD_DIR/$name" ] || continue
    cp "$CLONE_MOD_DIR/$name" "$WORK_DIR/$name.bak" || fail "could not back up $CLONE_MOD_DIR/$name"
  done
}

# drop_removed_module NAME: uninstall's rm of NAME failed, so NAME is still in the clone and needs no
# restoring — it leaves REMOVED_MODULES again.
drop_removed_module() {
  local kept="" name
  for name in $REMOVED_MODULES; do [ "$name" = "$1" ] || kept="$kept $name"; done
  REMOVED_MODULES="$kept"
}

# --- The agent note ----------------------------------------------------------------------------

# with_script_dir: copy stdin to stdout with every @@SCRIPT_DIR@@ replaced by the script's own directory.
# ENVIRON (not awk -v): a path is taken literally, backslashes and ampersands included.
with_script_dir() {
  awk -v p='@@SCRIPT_DIR@@' '{ while ((i = index($0, p)) > 0) $0 = substr($0, 1, i - 1) ENVIRON["SCRIPT_DIR"] substr($0, i + length(p)); print }'
}

# write_note: append the marked block to the agent's notes once; never rewrite the file.
write_note() {
  if [ -f "$NOTES_FILE" ] && grep -qF "$NOTE_START" "$NOTES_FILE"; then
    return 0
  fi
  {
    [ -f "$NOTES_FILE" ] && [ -s "$NOTES_FILE" ] && printf '\n'
    cat <<'NOTE' | with_script_dir
<!-- plantuml-preview start -->
## Files panel: PlantUML preview (plantuml-preview)

- `mods/my-files` (the shared clone of the stock `files` mod) carries the plugin's hook: an import
  of `./plantuml-preview.js` right after the stock `herdr` import in `main.js`, and three
  `// plantuml-preview: start` … `// plantuml-preview: end` regions — the first statement of `show`
  (resets the preview state on every call: another file, the tree, a context switch), right after
  the header's file-name element (the Preview / Source toggle row — the header's own builder chain
  is closed by that line, so the toggle is a row of the panel directly under the header), and inside
  the content branch of `render` (the preview branch: while a preview is shown the content area is
  the preview alone; in Source the stock editor branch runs as it is, so the stock lines are
  untouched). Two sibling modules sit next to `main.js`:
  `plantuml-preview.js` (the glue: app API, file access, the engine call, image rendering) and
  `plantuml-preview-logic.js` (the pure decisions, tested with node).
- A `.puml`, `.plantuml`, `.pu`, `.iuml` or `.wsd` file (any letter case) shows a Preview / Source
  toggle; every newly opened file starts in Source. Preview renders every diagram of the file into
  the hidden `.plantuml-preview/` folder at the root of the Herdr home (outside `mods/`; a Herdr
  reload happens on any save inside a mod folder, and images load only from the home), names each
  per-render folder by its creation time, deletes the previous folder of the same view copy once
  the new picture is shown, and sweeps folders older than ten minutes at a copy's first render.
  Nothing is ever written into the project. A syntax error shows PlantUML's message with its line
  number; a render over 10 seconds stops with a message; no engine (re-run this install, or put a
  `plantuml` on PATH) and files on other machines have their own messages; a vanished file shows
  the stock wording.
- The native PlantUML 1.2026.10 engine is in `plantuml-preview/` in the Herdr home, outside
  `mods/` (Herdr never scans or reloads it). Install downloaded it for the platform (macOS arm64,
  Linux x86_64 or Linux aarch64) from the pinned GitHub Releases archive, checked its byte size
  and SHA-256 against the pinned values before unpacking, and verified it by its version command.
  A download that failed or a platform without a native build only printed a warning: the preview
  falls back to a `plantuml` on PATH, and re-running install (or refresh) retries the download.
  Refresh downloads again only when the pinned version differs from the unpacked one.
- `layouts/my-layout.json` is a clone of the stock `main` layout whose Files block points at
  `my-files` (`"mod": "my-files"`; the block id stays `files`). The clones are shared with
  files-drag when that plugin is installed; its patch in the same clone stays untouched.
- Both clones belong to the user: Herdr never updates them. They were created by Herdr's own
  `mod.clone` / `layout.clone` commands, which the script re-runs after checking they are missing.
- Install (idempotent): `bash "@@SCRIPT_DIR@@/install.sh"`, or with the TUI plugin installed
  `herdr plugin action invoke plantuml-preview.install`. The path is the script's own directory:
  the `plantuml-preview` folder of a clone of `ablinovsibset-spec/herdr-plugins`, or the installed
  plugin directory; after a plugin update or reinstall it may change (`herdr plugin list`).
- Uninstall: `bash "@@SCRIPT_DIR@@/install.sh" uninstall`, or `herdr plugin action invoke
  plantuml-preview.uninstall`. It removes the hook, the two sibling modules and itself. Beside
  files-drag the clone and the layout stay; standalone the Files block returns to the stock `files`
  mod, `mods/my-files` is removed, and the engine folder (`plantuml-preview/` in the Herdr home,
  outside `mods/`, downloaded by install) is deleted when present.
- If the script says an anchor was not found, the clone is stale (Herdr was updated after it was
  made): `bash "@@SCRIPT_DIR@@/install.sh" refresh` re-applies the hook (with the TUI plugin:
  `herdr plugin action invoke plantuml-preview.refresh`) — standalone it re-creates the clone from
  the current stock mod, beside files-drag run files-drag's refresh first.
  Do not patch stock files (Herdr rewrites them on every start).
- Rollback: `herdr-app do layout.switch '{"name":"main"}'` (or Herdr's `ctrl-alt-shift-escape`),
  then delete `mods/my-files` and `layouts/my-layout.json` if they are not wanted, and this block.
<!-- plantuml-preview end -->
NOTE
  } >> "$NOTES_FILE" || fail "could not append the note to $NOTES_FILE"
  echo "appended the note to $NOTES_FILE"
}

# remove_note SRC DST: DST is SRC without the block from NOTE_START to NOTE_END (both inclusive) and
# the empty line install put before it. Returns 1 when the end marker is missing after the start
# marker: such a block is left for a person to remove.
remove_note() {
  awk '
    function out(s) { if (n++) printf "\n"; printf "%s", s }
    $0 == ENVIRON["NOTE_START"] { skipping = 1; held_valid = 0; next }
    skipping && $0 == ENVIRON["NOTE_END"] { skipping = 0; next }
    skipping { next }
    # Every other line is held back one step, so the empty line before the block can be dropped with it.
    {
      if (held_valid) { out(held); held_valid = 0 }
      if ($0 == "") { held = $0; held_valid = 1; next }
      out($0); next
    }
    END { if (skipping) exit 1; if (held_valid) out(held) }' "$1" > "$2"
}

# --- How install ends --------------------------------------------------------------------------

# finish_run: the mode is done and verified (Herdr's own check of the clone ran, check_mod). Print
# Herdr's status; from here on a failure must not undo the work (the changes are forgotten), then
# the engine download is attempted (it only warns) and the agent note is written.
finish_run() {
  show_status
  forget_changes
  install_engine
  write_note
}

# --- The engine --------------------------------------------------------------------------------
# Everything here only warns, never fails the install: the Files patch stays installed and the
# preview falls back to a plantuml on PATH. A later install retries the download — or, with
# $PLANTUML_ARCHIVE set, re-checks that pre-fetched archive instead. Runs after forget_changes,
# so nothing it does is ever rolled back — its staging lives in $WORK_DIR, and the only thing it
# puts into the home is the verified engine itself.

warn_engine() { printf 'install.sh: warning: %s\n' "$*" >&2; }

# engine_fallback_note: the tail of every engine warning — what the preview uses instead and how
# the download comes back.
engine_fallback_note() {
  local found
  found=$(command -v plantuml 2>/dev/null) || found=""
  if [ -n "$found" ]; then
    printf 'the preview will use the plantuml on PATH (%s); re-running install retries the download' "$found"
  else
    printf 'no plantuml was found on PATH to fall back to; re-running install with a network retries the download'
  fi
}

# detect_engine_platform: uname decides (the same platforms the manifest declares). Sets
# ENGINE_PLATFORM ("macos-arm64", "linux-amd64", "linux-arm64", or "" when unsupported) and, when
# empty, ENGINE_UNSUPPORTED_REASON.
detect_engine_platform() {
  local os arch
  os=$(uname -s 2>/dev/null) || os=""
  arch=$(uname -m 2>/dev/null) || arch=""
  case "$os/$arch" in
    Darwin/arm64) ENGINE_PLATFORM=macos-arm64; return 0 ;;
    Linux/x86_64) ENGINE_PLATFORM=linux-amd64; return 0 ;;
    Linux/arm64 | Linux/aarch64) ENGINE_PLATFORM=linux-arm64; return 0 ;;
    Darwin/*) ENGINE_PLATFORM=""; ENGINE_UNSUPPORTED_REASON="Intel macOS has no native PlantUML build"; return 0 ;;
    */*) ENGINE_PLATFORM=""; ENGINE_UNSUPPORTED_REASON="Windows and other systems are not supported by this plugin"; return 0 ;;
    *) ENGINE_PLATFORM=""; ENGINE_UNSUPPORTED_REASON="the platform could not be detected (uname failed)"; return 0 ;;
  esac
}

# engine_up_to_date: the engine folder already holds a runnable engine reporting the pinned version
# — the download can be skipped. Refresh reuses this same check: it downloads again only when the
# pinned version differs from the unpacked one.
engine_up_to_date() {
  [ -x "$ENGINE_DIR/$ENGINE_EXEC" ] || return 1
  "$ENGINE_DIR/$ENGINE_EXEC" -version 2>/dev/null | grep -qF "PlantUML version $PLANTUML_VERSION"
}

# install_engine: stage the pinned archive — a download, or a pre-fetched one from $PLANTUML_ARCHIVE —
# verify (byte size, then SHA-256), unpack whole, make runnable, verify by the version command,
# delete the staged copy. Skipped when the unpacked version already matches the pinned one: a
# provisioned engine folder wins over both sources. The staging lives in $WORK_DIR (outside the
# watched folders); the unpacked engine moves into the home through a hidden staging folder (a
# cross-volume move may be a copy, and the EXIT trap cleans a partial one), then renames onto
# $ENGINE_DIR in one step. A pre-fetched archive is copied onto the staging spot and never touched
# itself, so a failed or successful run leaves the user's file exactly as it was.
install_engine() {
  detect_engine_platform
  if [ -z "$ENGINE_PLATFORM" ]; then
    warn_engine "no engine will be downloaded: $ENGINE_UNSUPPORTED_REASON. $(engine_fallback_note)"
    return 0
  fi
  local pin_var="PIN_${ENGINE_PLATFORM//-/_}"
  ENGINE_PIN="${!pin_var:-}" # the platform's pinned record: <asset>|<bytes>|<sha256>|<executable>
  if [ -z "$ENGINE_PIN" ]; then
    warn_engine "no pinned engine record for $ENGINE_PLATFORM. $(engine_fallback_note)"
    return 0
  fi
  IFS='|' read -r ENGINE_ASSET ENGINE_BYTES ENGINE_SHA ENGINE_EXEC <<< "$ENGINE_PIN"
  if engine_up_to_date; then
    echo "the PlantUML $PLANTUML_VERSION engine is already unpacked in $ENGINE_DIR, skipping the download"
    return 0
  fi
  local tool
  for tool in shasum unzip; do
    command -v "$tool" > /dev/null 2>&1 || { warn_engine "$tool is not on PATH, the engine cannot be installed. $(engine_fallback_note)"; return 0; }
  done

  local staged="$WORK_DIR/$ENGINE_ASSET" rc origin="download"
  if [ -n "${PLANTUML_ARCHIVE:-}" ]; then
    origin="archive" # the staged copy came from a file, so the failure warnings name an archive
    if [ ! -f "$PLANTUML_ARCHIVE" ]; then
      warn_engine "the engine archive was not found: PLANTUML_ARCHIVE=$PLANTUML_ARCHIVE does not name an existing file. $(engine_fallback_note)"
      return 0
    fi
    cp "$PLANTUML_ARCHIVE" "$staged" || { warn_engine "the engine archive could not be copied from PLANTUML_ARCHIVE=$PLANTUML_ARCHIVE. $(engine_fallback_note)"; return 0; }
  else
    command -v curl > /dev/null 2>&1 || { warn_engine "curl is not on PATH, the engine cannot be downloaded. $(engine_fallback_note)"; return 0; }
    curl -fSL -o "$staged" "https://github.com/plantuml/plantuml/releases/download/v$PLANTUML_VERSION/$ENGINE_ASSET" 2>"$WORK_DIR/curl.err"
    rc=$?
    if [ "$rc" -ne 0 ]; then
      warn_engine "the engine download failed (curl exited $rc: $(oneline "$WORK_DIR/curl.err")). $(engine_fallback_note)"
      return 0
    fi
    if [ ! -f "$staged" ]; then
      warn_engine "the engine download produced no file. $(engine_fallback_note)"
      return 0
    fi
  fi

  local bytes
  bytes=$(wc -c < "$staged") || bytes=0
  bytes=$((bytes + 0))
  if [ "$bytes" -ne "$ENGINE_BYTES" ]; then
    warn_engine "the engine $origin is incomplete — expected $ENGINE_BYTES bytes, got $bytes (a truncated $origin). $(engine_fallback_note)"
    rm -f "$staged"
    return 0
  fi

  local sha
  sha=$(shasum -a 256 < "$staged") || { warn_engine "the engine $origin could not be hashed (shasum failed). $(engine_fallback_note)"; rm -f "$staged"; return 0; }
  sha=${sha%% *} # shasum on stdin prints "HASH -"
  if [ "$sha" != "$ENGINE_SHA" ]; then
    warn_engine "the engine $origin failed its SHA-256 check (expected $ENGINE_SHA, got $sha — a truncated or tampered $origin, never unpacked). $(engine_fallback_note)"
    rm -f "$staged"
    return 0
  fi

  rm -rf "$WORK_DIR/engine"
  mkdir -p "$WORK_DIR/engine"
  unzip -q "$staged" -d "$WORK_DIR/engine" 2>"$WORK_DIR/unzip.err"
  rc=$?
  rm -f "$staged" # the staged copy goes once it has been unpacked — never the user's archive
  if [ "$rc" -ne 0 ]; then
    warn_engine "the engine archive could not be unpacked (unzip exited $rc: $(oneline "$WORK_DIR/unzip.err")). $(engine_fallback_note)"
    return 0
  fi
  if [ ! -f "$WORK_DIR/engine/$ENGINE_EXEC" ]; then
    warn_engine "the unpacked engine archive does not contain $ENGINE_EXEC. $(engine_fallback_note)"
    return 0
  fi
  chmod +x "$WORK_DIR/engine/$ENGINE_EXEC" || { warn_engine "could not make $ENGINE_EXEC runnable. $(engine_fallback_note)"; return 0; }
  if ! "$WORK_DIR/engine/$ENGINE_EXEC" -version 2>"$WORK_DIR/version.err" | grep -qF "PlantUML version $PLANTUML_VERSION"; then
    warn_engine "the unpacked engine did not report PlantUML version $PLANTUML_VERSION ($(oneline "$WORK_DIR/version.err")). $(engine_fallback_note)"
    return 0
  fi

  if [ -d "$ENGINE_DIR" ]; then
    rm -rf "$ENGINE_DIR" || { warn_engine "could not replace the engine folder $ENGINE_DIR. $(engine_fallback_note)"; return 0; }
  fi
  HOME_STAGING="$HERDR_HOME/.plantuml-preview.$$.new"
  mv "$WORK_DIR/engine" "$HOME_STAGING" || { warn_engine "could not move the unpacked engine into $HERDR_HOME. $(engine_fallback_note)"; return 0; }
  mv "$HOME_STAGING" "$ENGINE_DIR" || { warn_engine "could not put the engine into $ENGINE_DIR. $(engine_fallback_note)"; return 0; }
  HOME_STAGING=""
  if [ "$origin" = archive ]; then
    echo "verified and unpacked the PlantUML $PLANTUML_VERSION engine from PLANTUML_ARCHIVE=$PLANTUML_ARCHIVE (byte size and SHA-256 checked) into $ENGINE_DIR"
  else
    echo "downloaded and verified the PlantUML $PLANTUML_VERSION engine ($ENGINE_ASSET, byte size and SHA-256 checked) into $ENGINE_DIR"
  fi
}

# --- install -----------------------------------------------------------------------------------

install_preview() {
  local mod_state=missing layout_state=missing need_mod=0 need_layout=0 need_note=0
  local missing_modules="" name anchor # the sibling modules the clone lacks — their names, space separated

  if [ -d "$CLONE_MOD_DIR" ]; then
    [ -f "$CLONE_MOD_JS" ] || fail "$CLONE_MOD_JS is missing: mods/my-files is not a working clone. Remove the folder and re-run, or rebuild it from the stock mod"
    block_state "$CLONE_MOD_JS"
    if [ "$BLOCK_STARTS" -eq 3 ] && [ "$BLOCK_ENDS" -eq 3 ] && [ "$BLOCK_IMPORTS" -eq 1 ]; then mod_state=patched
    elif [ "$BLOCK_STARTS" -eq 0 ] && [ "$BLOCK_ENDS" -eq 0 ] && [ "$BLOCK_IMPORTS" -eq 0 ]; then mod_state=unpatched
    else
      fail "the marked block in $CLONE_MOD_JS is damaged ($BLOCK_STARTS start and $BLOCK_ENDS end lines, and the hook's import line $BLOCK_IMPORTS times, expected 3 of each and one import): remove the block by hand or rebuild the clone, then re-run"
    fi
  fi
  if [ -f "$CLONE_LAYOUT" ]; then
    if [ "$(count_lines_with "$LAYOUT_REPLACEMENT" "$CLONE_LAYOUT")" -gt 0 ]; then layout_state=patched; else layout_state=unpatched; fi
  fi
  missing_modules=$(clone_modules missing)
  if ! { [ -f "$NOTES_FILE" ] && grep -qF "$NOTE_START" "$NOTES_FILE"; }; then need_note=1; fi
  [ "$mod_state" = patched ] || need_mod=1
  [ "$layout_state" = patched ] || need_layout=1

  if [ "$need_mod" = 0 ] && [ "$need_layout" = 0 ] && [ -z "$missing_modules" ] && [ "$need_note" = 0 ]; then
    # Everything is in place: change nothing, switch nothing.
    echo "already installed: the marked block, the sibling modules, layouts/$CLONE_LAYOUT_NAME.json and the note are in place, nothing to do"
  else
    pre_flight
    # The plugin must be complete before anything is written into the Herdr home.
    require_plugin_modules install
    # Validate the anchors on the stock sources before creating anything.
    if [ "$need_mod" = 1 ]; then
      for anchor in "${MOD_ANCHORS[@]}"; do require_stock_anchor "$anchor" "$STOCK_MOD_JS"; done
    fi
    if [ "$need_layout" = 1 ]; then require_stock_layout_anchor "$LAYOUT_ANCHOR" "$STOCK_LAYOUT"; fi

    if [ ! -d "$CLONE_MOD_DIR" ]; then
      CREATED_MOD=1
      herdr_clone mod files "$CLONE_MOD_NAME"
    fi
    if [ ! -f "$CLONE_LAYOUT" ]; then
      CREATED_LAYOUT=1
      SHOWN_CHANGED=1 # layout.clone shows the clone
      herdr_clone layout main "$CLONE_LAYOUT_NAME"
    fi
    [ -d "$CLONE_MOD_DIR" ] && [ -f "$CLONE_MOD_JS" ] || fail "Herdr did not create $CLONE_MOD_JS"
    [ -f "$CLONE_LAYOUT" ] || fail "Herdr did not create $CLONE_LAYOUT"

    # Compute the patched files outside the Herdr home and validate them before anything is replaced.
    # The anchors are validated against the clone that is actually there — never against the stock
    # source alone: a clone made by an older Herdr may lack them.
    if [ "$need_mod" = 1 ]; then
      for anchor in "${MOD_ANCHORS[@]}"; do require_clone_anchor "$anchor" "$CLONE_MOD_JS"; done
      patch_mod "$CLONE_MOD_JS" "$WORK_DIR/mod-main.js" || fail "could not compute the patched mod"
      verify_patched_mod "$WORK_DIR/mod-main.js"
      [ "$CREATED_MOD" = 1 ] || cp "$CLONE_MOD_JS" "$WORK_DIR/mod-main.js.bak" || fail "could not back up $CLONE_MOD_JS"
    fi
    if [ "$need_layout" = 1 ]; then
      local n
      n=$(count_lines_with "$LAYOUT_ANCHOR" "$CLONE_LAYOUT")
      if [ "$n" -eq 0 ]; then
        fail "anchor not found in $CLONE_LAYOUT ($LAYOUT_ANCHOR): the Files block does not reference the stock files mod (changed by hand or by another plugin?). Nothing was patched"
      fi
      patch_layout "$CLONE_LAYOUT" "$WORK_DIR/my-layout.json" || fail "could not compute the patched layout"
      verify_patched_layout "$WORK_DIR/my-layout.json"
      [ "$CREATED_LAYOUT" = 1 ] || cp "$CLONE_LAYOUT" "$WORK_DIR/my-layout.json.bak" || fail "could not back up $CLONE_LAYOUT"
    fi
    # shellcheck disable=SC2086  # the list is split into module names by design (they carry no spaces)
    stage_modules $missing_modules

    # Write. The mod first (the block and the modules belong together), then the modules, then the layout.
    if [ "$need_mod" = 1 ]; then
      PATCHED_MOD=1
      replace_file "$WORK_DIR/mod-main.js" "$CLONE_MOD_JS" || fail "could not write $CLONE_MOD_JS"
    fi
    # shellcheck disable=SC2086  # as above
    write_modules $missing_modules
    if [ "$need_layout" = 1 ]; then
      PATCHED_LAYOUT=1
      replace_file "$WORK_DIR/my-layout.json" "$CLONE_LAYOUT" || fail "could not write $CLONE_LAYOUT"
    fi
    echo "installed: the PlantUML preview is switched on in mods/$CLONE_MOD_NAME and layouts/$CLONE_LAYOUT_NAME.json (.puml files open as source until Preview is clicked)"
  fi

  check_mod
  # This run did some work: the user must end on the clone, even when only the mod was repaired.
  if [ "$need_mod" = 1 ] || [ "$need_layout" = 1 ]; then ensure_layout_shown; fi
  finish_run
}

# --- uninstall ---------------------------------------------------------------------------------
# Return what install changed, nothing else: the marked block, the sibling modules, the note and
# the engine folder go — the engine folder (this plugin's download) is deleted whenever it exists,
# beside files-drag included; a later install retries the download by design. While the clone still
# carries another plugin's block (files-drag's), the clone and the layout are left untouched.
# Otherwise the layout's Files block points back at the stock Files mod, and the clone is set aside
# (hidden inside mods/, which ignores hidden entries) and deleted once the run is verified; the
# layout clone stays (other plugins may use it).

uninstall_preview() {
  local did_work=0 done="" drag_present=0
  local clone_exists=0 remove_block=0
  local doomed_modules="" need_note=0 revert_layout=0 remove_clone=0 remove_engine=0
  local name # the sibling modules this run removes: their names, space separated

  [ -d "$CLONE_MOD_DIR" ] && [ -f "$CLONE_MOD_JS" ] && clone_exists=1

  if [ "$clone_exists" = 1 ]; then
    block_state "$CLONE_MOD_JS"
    if [ "$BLOCK_STARTS" -gt 0 ] || [ "$BLOCK_ENDS" -gt 0 ] || [ "$BLOCK_IMPORTS" -gt 0 ]; then
      [ "$BLOCK_STARTS" -eq "$BLOCK_ENDS" ] || fail "the marked block in $CLONE_MOD_JS is damaged ($BLOCK_STARTS start and $BLOCK_ENDS end lines): remove it by hand, then re-run uninstall"
      remove_block=1
    fi
    doomed_modules=$(clone_modules present)
  fi
  if [ -f "$NOTES_FILE" ] && grep -qF "$NOTE_START" "$NOTES_FILE"; then need_note=1; fi
  if [ -f "$CLONE_LAYOUT" ] && [ "$(count_lines_with "$LAYOUT_REPLACEMENT" "$CLONE_LAYOUT")" -gt 0 ]; then revert_layout=1; fi
  [ -d "$ENGINE_DIR" ] && remove_engine=1
  # Without any trace of this plugin there is nothing to uninstall — the clone and the layout stay
  # whatever they point at (a Files block pointed at my-files is no proof this plugin put it there).
  # With traces: another plugin's patch in the same clone (files-drag's drag source) keeps the clone
  # and the layout in place; otherwise the clone is this plugin's to remove — the layout goes back
  # to the stock mod. The engine folder goes in every case where it exists.
  if [ "$clone_exists" = 1 ] && [ "$(count_lines_with "$DRAG_MARKER" "$CLONE_MOD_JS")" -gt 0 ]; then
    drag_present=1
  fi
  [ "$remove_block$need_note$remove_engine" = "000" ] && [ -z "$doomed_modules" ] || did_work=1
  if [ "$did_work" = 1 ]; then
    if [ "$clone_exists" = 1 ] && [ "$drag_present" = 0 ]; then
      remove_clone=1
      doomed_modules="" # the modules are inside the clone and go with it
    else
      revert_layout=0
      remove_clone=0
    fi
  else
    revert_layout=0
    remove_clone=0
  fi

  pre_flight
  if [ "$did_work" = 0 ]; then
    echo "nothing to uninstall: neither mods/$CLONE_MOD_NAME, the marked block, the sibling modules, the note nor the engine folder is in $HERDR_HOME"
  else
    # Compute every edit outside the Herdr home and validate it before anything is replaced.
    if [ "$revert_layout" = 1 ]; then
      unpatch_layout "$CLONE_LAYOUT" "$WORK_DIR/my-layout.json" || fail "could not compute the reverted layout"
      verify_unpatched_layout "$WORK_DIR/my-layout.json"
      cp "$CLONE_LAYOUT" "$WORK_DIR/my-layout.json.bak" || fail "could not back up $CLONE_LAYOUT"
    fi
    if [ "$remove_block" = 1 ]; then
      strip_mod "$CLONE_MOD_JS" "$WORK_DIR/mod-main.js" || fail "could not compute the stripped mod"
      verify_stripped_mod "$CLONE_MOD_JS" "$WORK_DIR/mod-main.js"
      cp "$CLONE_MOD_JS" "$WORK_DIR/mod-main.js.bak" || fail "could not back up $CLONE_MOD_JS"
    fi
    for name in $doomed_modules; do
      cp "$CLONE_MOD_DIR/$name" "$WORK_DIR/$name.removed" || fail "could not copy $CLONE_MOD_DIR/$name aside"
    done
    if [ "$need_note" = 1 ]; then
      if [ "$(count_lines_with "$NOTE_START" "$NOTES_FILE")" -eq 1 ] && [ "$(count_lines_with "$NOTE_END" "$NOTES_FILE")" -eq 1 ] \
         && remove_note "$NOTES_FILE" "$WORK_DIR/AGENTS.local.md"; then
        [ -n "$(tail -c 1 "$NOTES_FILE")" ] && printf '\n' >> "$WORK_DIR/AGENTS.local.md"
        cp "$NOTES_FILE" "$WORK_DIR/AGENTS.local.md.bak" || fail "could not back up $NOTES_FILE"
      else
        echo "cannot find this plugin's block in $NOTES_FILE (from $NOTE_START to $NOTE_END): remove it by hand"
        need_note=0
      fi
    fi

    # Write. The layout first (nothing may point at a folder about to disappear), then the clone
    # (reverted in place beside files-drag; set aside standalone, which takes the block and the
    # modules with it), then the engine folder, then the modules (beside files-drag), then the note.
    if [ "$revert_layout" = 1 ]; then
      REMOVED_LAYOUT_REF=1
      replace_file "$WORK_DIR/my-layout.json" "$CLONE_LAYOUT" || fail "could not write $CLONE_LAYOUT"
      done="$done the Files block of layouts/$CLONE_LAYOUT_NAME.json points at the stock files mod again,"
    fi
    if [ "$remove_clone" = 1 ]; then
      CLONE_ASIDE="$HERDR_HOME/mods/.$CLONE_MOD_NAME.$$.old"
      mv "$CLONE_MOD_DIR" "$CLONE_ASIDE" || { CLONE_ASIDE=""; fail "could not remove $CLONE_MOD_DIR"; }
      done="$done mods/$CLONE_MOD_NAME is removed,"
    elif [ "$remove_block" = 1 ]; then
      PATCHED_MOD=1
      replace_file "$WORK_DIR/mod-main.js" "$CLONE_MOD_JS" || fail "could not write $CLONE_MOD_JS"
      done="$done the marked block is removed from mods/$CLONE_MOD_NAME/main.js,"
    fi
    if [ "$remove_engine" = 1 ]; then
      ENGINE_ASIDE="$HERDR_HOME/.plantuml-preview.$$.old"
      mv "$ENGINE_DIR" "$ENGINE_ASIDE" || { ENGINE_ASIDE=""; fail "could not remove $ENGINE_DIR"; }
      done="$done the engine folder is deleted,"
    fi
    for name in $doomed_modules; do
      REMOVED_MODULES="$REMOVED_MODULES $name" # before the rm (like every rollback entry): a signal during it must put the module back
      rm "$CLONE_MOD_DIR/$name" || { drop_removed_module "$name"; fail "could not remove $CLONE_MOD_DIR/$name"; }
      done="$done $name is removed,"
    done
    if [ "$need_note" = 1 ]; then
      NOTE_CHANGED=1
      replace_file "$WORK_DIR/AGENTS.local.md" "$NOTES_FILE" || fail "could not write $NOTES_FILE"
      done="$done the agent note is removed,"
    fi
    echo "uninstalled:${done%,}"
  fi
  show_status
  forget_changes
}

# --- refresh -----------------------------------------------------------------------------------
# Re-apply this plugin's marked block and sibling modules onto the current Files clone, leaving
# files-drag's block in it byte for byte: the clone is stripped of this plugin's regions and of the
# hook's import line, the anchors are validated against the clone that is actually there, and the
# patch is computed again (a correct clone comes out byte-identical; a hand-edited region is
# repaired). The layout clone is never touched. The engine is downloaded again only when the
# pinned version differs from the unpacked one, and the note is re-applied. This installer never
# runs files-drag's.

refresh_preview() {
  [ -d "$CLONE_MOD_DIR" ] || fail "nothing to refresh, run install first: $CLONE_MOD_DIR does not exist"
  [ -f "$CLONE_MOD_JS" ] || fail "$CLONE_MOD_JS is missing: mods/my-files is not a working clone. Remove the folder and re-run, or rebuild it from the stock mod"
  require_plugin_modules refresh
  pre_flight

  block_state "$CLONE_MOD_JS"
  [ "$BLOCK_STARTS" -eq "$BLOCK_ENDS" ] || fail "the marked block in $CLONE_MOD_JS is damaged ($BLOCK_STARTS start and $BLOCK_ENDS end lines): remove it by hand, then re-run refresh"

  # This plugin's traces out, everything else (files-drag's patch included) kept byte for byte.
  strip_mod "$CLONE_MOD_JS" "$WORK_DIR/refresh-base.js" || fail "could not compute the stripped clone"
  verify_stripped_mod "$CLONE_MOD_JS" "$WORK_DIR/refresh-base.js"

  # The anchors are validated against the clone that is actually there — never against the stock
  # source alone: a clone made by an older Herdr may lack them. A missing anchor makes the clone
  # stale: standalone it is re-created from the current stock Files mod (the previous clone is kept
  # under mods-old/), while a clone that also carries files-drag's patch is refused — rebuilding it
  # would drop that block. An anchor that is not unique is a hand edit: refused.
  local stale=0 recreated=0 anchor n
  for anchor in "${MOD_ANCHORS[@]}"; do
    n=$(count_whole_lines "$anchor" "$WORK_DIR/refresh-base.js")
    refuse_ambiguous_anchor "$n" "$WORK_DIR/refresh-base.js" "$anchor" "Nothing was written"
    if [ "$n" -eq 0 ]; then stale=1; fi
  done
  if [ "$stale" = 1 ]; then
    if [ "$(count_lines_with "$DRAG_MARKER" "$WORK_DIR/refresh-base.js")" -gt 0 ]; then
      fail "the clone is stale — Herdr was updated after mods/$CLONE_MOD_NAME was made — and it carries files-drag's patch, which rebuilding the clone from stock would drop. Rebuild the clone with files-drag's refresh first, then re-run this refresh: bash \"$SCRIPT_DIR/install.sh\" refresh. Nothing was written"
    fi
    for anchor in "${MOD_ANCHORS[@]}"; do require_stock_anchor "$anchor" "$STOCK_MOD_JS"; done
    local stamp stash
    stamp=$(date +%Y%m%d-%H%M%S)
    stash="$HERDR_HOME/mods-old/$CLONE_MOD_NAME.old-$stamp"
    mkdir -p "$HERDR_HOME/mods-old" || fail "cannot create $HERDR_HOME/mods-old"
    n=1
    while [ -e "$stash" ]; do stash="$HERDR_HOME/mods-old/$CLONE_MOD_NAME.old-$stamp-$n"; n=$((n + 1)); done
    REFRESH_STASH="$stash"
    mv "$CLONE_MOD_DIR" "$stash" || { REFRESH_STASH=""; fail "could not move $CLONE_MOD_DIR aside to $stash"; }
    echo "previous clone kept at $stash"
    CREATED_MOD=1
    recreated=1
    herdr_clone mod files "$CLONE_MOD_NAME"
    [ -f "$CLONE_MOD_JS" ] || fail "Herdr did not create $CLONE_MOD_JS"
    strip_mod "$CLONE_MOD_JS" "$WORK_DIR/refresh-base.js" || fail "could not compute the stripped clone"
    for anchor in "${MOD_ANCHORS[@]}"; do
      require_clone_anchor "$anchor" "$WORK_DIR/refresh-base.js"
    done
  fi

  patch_mod "$WORK_DIR/refresh-base.js" "$WORK_DIR/mod-main.js" || fail "could not compute the patched mod"
  verify_patched_mod "$WORK_DIR/mod-main.js"
  cp "$CLONE_MOD_JS" "$WORK_DIR/mod-main.js.bak" || fail "could not back up $CLONE_MOD_JS"
  backup_modules "${MODULE_NAMES[@]}" # refresh overwrites the modules; install only writes missing ones
  stage_modules "${MODULE_NAMES[@]}"

  # Write. The mod first (the block and the modules belong together), then the modules.
  PATCHED_MOD=1
  replace_file "$WORK_DIR/mod-main.js" "$CLONE_MOD_JS" || fail "could not write $CLONE_MOD_JS"
  write_modules "${MODULE_NAMES[@]}"

  check_mod
  finish_run
  if [ "$recreated" = 1 ]; then
    echo "refreshed: mods/$CLONE_MOD_NAME was re-created from the current stock Files mod and patched"
  else
    echo "refreshed: the marked block and the sibling modules were re-applied onto mods/$CLONE_MOD_NAME (files-drag's patch in it, if any, is untouched; the layout clone is untouched)"
  fi
}

# --- main --------------------------------------------------------------------------------------
if [ "$MODE" = uninstall ]; then uninstall_preview; elif [ "$MODE" = refresh ]; then refresh_preview; else install_preview; fi
