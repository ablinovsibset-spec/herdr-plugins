#!/usr/bin/env bash
# space-folder (a plugin of ablinovsibset-spec/herdr-plugins): the "+" of the Herdr desktop spaces
# sidebar asks which folder the new space lives in, instead of always taking the focused terminal's
# working directory.
#
# Usage: install.sh [install|uninstall]
#   install    (default) clone the stock spaces mod and main layout through Herdr, patch the sidebar
#              clone's header "+" to open the OS folder picker, show the cloned layout (idempotent)
#   uninstall  return the spaces block of my-layout to the stock spaces mod, delete mods/my-spaces
#              and the agent note
#   --help     show this help
# Works with HERDR_APP_HOME when set, otherwise ~/.config/herdr-app. Bash 3.2 + BSD awk/grep/sed only.

set -u

# --- Rollback state ----------------------------------------------------------------------------
# What this run has changed in the Herdr home so far. Set right BEFORE each change, so a failure in
# the middle of a change still restores a sane state. Herdr keeps working on the last working version.
CREATED_CLONE=0      # this run cloned mods/my-spaces
CREATED_LAYOUT=0     # this run cloned layouts/my-layout.json
PATCHED_CLONE=0      # this run replaced the clone's main.js (backup: $WORK_DIR/clone-main.js.bak)
HELPERS_BEFORE=""    # this run wrote the clone's helper files: "name=present|absent ..." for each
PATCHED_LAYOUT=0     # this run replaced layouts/my-layout.json (backup: $WORK_DIR/my-layout.json.bak)
CREATED_OVERLAY=0    # this run placed the plugin's own mod, mods/space-folder
OVERLAY_ASIDE=""     # a mods/space-folder that existed before this run replaced it (uninstall/repair)
NOTE_CHANGED=0       # this run appended the note to AGENTS.local.md, or uninstall removed the block
NOTE_BACKUP=""       # the notes file as it was before that ("" while NOTE_CHANGED is 1: it did not exist)
REMOVED_LAYOUT_REF=0 # uninstall: this run returned the spaces block to the stock mod (backup as above)
CLONE_ASIDE=""       # uninstall: where mods/my-spaces was moved to
TEMP_FILE=""         # a hidden temporary file in the Herdr home on its way onto a target (replace_file)
TEMP_DIR=""          # a hidden temporary directory in the Herdr home on its way onto a target (place_overlay)
KEEP_WORK_DIR=0      # a rollback could not restore a backup: keep $WORK_DIR (and the backup) for the person
SHOWN_BEFORE=""      # the layout Herdr showed before this run
SHOWN_CHANGED=0      # this run switched the shown layout (layout.clone switches too)

# replace_file SRC DST: put SRC (computed and verified in $WORK_DIR) at DST without ever showing Herdr
# a half-written DST: SRC is moved to a hidden temporary file next to DST (Herdr ignores hidden files; a
# move from the temporary directory may be a copy on another volume), which is then renamed onto DST.
# The temporary file is tracked in TEMP_FILE, so a rollback (or an interrupt) removes it.
replace_file() {
  TEMP_FILE="${2%/*}/.${2##*/}.$$.tmp"
  mv "$1" "$TEMP_FILE" && mv -f "$TEMP_FILE" "$2" || return 1
  TEMP_FILE=""
}

# restore_file BACKUP TARGET: put BACKUP back at TARGET, unless TARGET still is BACKUP (a write that
# could not even start leaves it as it was). A backup that cannot be put back is kept for the person.
restore_file() {
  cmp -s "$1" "$2" && return 0
  replace_file "$1" "$2" && return 0
  KEEP_WORK_DIR=1
  echo "rollback: could not restore $2, the backup is kept at $1" >&2
}

# any_change: true when any of the run's change flags above is set — the sum rollback's guard
# needs. Each new flag joins it here, and nowhere else.
any_change() {
  [ "$((CREATED_CLONE + CREATED_LAYOUT + PATCHED_CLONE + PATCHED_LAYOUT + CREATED_OVERLAY + SHOWN_CHANGED + NOTE_CHANGED + REMOVED_LAYOUT_REF))" -ne 0 ]
}

# rollback: best-effort restore of everything this run changed; never fails itself. The shown layout
# goes back first, so nothing on screen refers to a mod that is about to disappear.
rollback() {
  local item name state
  if ! any_change && [ -z "$TEMP_FILE$TEMP_DIR$HELPERS_BEFORE" ]; then
    return 0
  fi
  echo "rolling back: restoring $HERDR_HOME to the state before this run" >&2
  if [ "$SHOWN_CHANGED" = 1 ]; then
    if [ -z "$SHOWN_BEFORE" ]; then
      echo "rollback: the layout shown before this run is unknown; check 'herdr-app status' and switch if needed" >&2
    elif [ "$SHOWN_BEFORE" != "$CLONE_LAYOUT_NAME" ] && ! herdr-app 'do' layout.switch "{\"name\":\"$SHOWN_BEFORE\"}" >/dev/null 2>&1; then
      echo "rollback: could not show layout $SHOWN_BEFORE again; run: herdr-app do layout.switch '{\"name\":\"$SHOWN_BEFORE\"}'" >&2
    fi
  fi
  if [ "$NOTE_CHANGED" = 1 ]; then
    if [ -z "$NOTE_BACKUP" ]; then
      rm -f "$NOTES_FILE"
    else
      restore_file "$NOTE_BACKUP" "$NOTES_FILE"
    fi
  fi
  if [ -n "$CLONE_ASIDE" ]; then
    rm -rf "$CLONE_DIR"
    mv "$CLONE_ASIDE" "$CLONE_DIR" || echo "rollback: the spaces clone is kept at $CLONE_ASIDE; move it back to $CLONE_DIR" >&2
  elif [ "$CREATED_CLONE" = 1 ]; then
    rm -rf "$CLONE_DIR"
  else
    if [ -n "$HELPERS_BEFORE" ]; then
      for item in $HELPERS_BEFORE; do
        name=${item%%=*}; state=${item#*=}
        if [ "$state" = present ]; then
          restore_file "$WORK_DIR/clone-$name.bak" "$CLONE_DIR/$name"
        else
          rm -f "$CLONE_DIR/$name"
        fi
      done
    fi
    if [ "$PATCHED_CLONE" = 1 ]; then
      restore_file "$WORK_DIR/clone-main.js.bak" "$CLONE_JS"
    fi
  fi
  if [ -n "$OVERLAY_ASIDE" ]; then
    rm -rf "$OVERLAY_DIR"
    mv "$OVERLAY_ASIDE" "$OVERLAY_DIR" || echo "rollback: the space-folder mod is kept at $OVERLAY_ASIDE; move it back to $OVERLAY_DIR" >&2
  elif [ "$CREATED_OVERLAY" = 1 ]; then
    rm -rf "$OVERLAY_DIR"
  fi
  [ -z "$TEMP_DIR" ] || rm -rf "$TEMP_DIR"
  if [ "$CREATED_LAYOUT" = 1 ]; then
    rm -f "$CLONE_LAYOUT"
  elif [ "$PATCHED_LAYOUT$REMOVED_LAYOUT_REF" != "00" ]; then
    restore_file "$WORK_DIR/my-layout.json.bak" "$CLONE_LAYOUT"
  fi
  [ -z "$TEMP_FILE" ] || rm -f "$TEMP_FILE"
  return 0
}

# forget_changes: the mode worked and was verified by Herdr; from here on a failure must not undo it
# (e.g. a note that cannot be written). What was set aside for a rollback is deleted for real now.
forget_changes() {
  rm -rf "$CLONE_ASIDE" "$OVERLAY_ASIDE" 2>/dev/null
  CREATED_CLONE=0 CREATED_LAYOUT=0 PATCHED_CLONE=0 HELPERS_BEFORE="" PATCHED_LAYOUT=0
  CREATED_OVERLAY=0 OVERLAY_ASIDE=""
  NOTE_CHANGED=0 NOTE_BACKUP="" REMOVED_LAYOUT_REF=0 CLONE_ASIDE="" TEMP_FILE="" TEMP_DIR="" SHOWN_CHANGED=0
}

# fail MESSAGE...: report and exit 1, after restoring everything this run had changed.
fail() {
  printf 'install.sh: error: %s\n' "$*" >&2
  rollback
  exit 1
}

case "${1:-}" in
  install | "") MODE=install ;;
  uninstall) MODE=uninstall ;;
  -h | --help | help)
    cat <<'EOF'
Usage: install.sh [install|uninstall]

  install    (default) Clone the stock Herdr spaces mod and main layout through Herdr, patch the
             sidebar clone's header "+" to ask which folder the new space lives in (the OS folder
             picker; the chosen folder goes to the stock space.new command with every other argument
             default, a cancelled picker creates nothing, a remote focused space keeps the plain
             stock command), and show the cloned layout. Re-running it changes nothing when
             everything is already in place.
  uninstall  Return the spaces block of my-layout to the stock spaces mod, delete mods/my-spaces
             and the agent note. my-layout itself and my-files (files-drag) are left alone.

Home: $HERDR_APP_HOME or ~/.config/herdr-app
Full rollback without uninstall: herdr-app do layout.switch '{"name":"main"}' (or ctrl-alt-shift-escape)
EOF
    exit 0 ;;
  *)
    echo "install.sh: unexpected argument '$1' (expected install or uninstall)" >&2
    echo "Usage: install.sh [install|uninstall]" >&2
    exit 2 ;;
esac
if [ $# -gt 1 ]; then
  echo "install.sh: unexpected argument '$2' (only one mode, install or uninstall, is accepted)" >&2
  echo "Usage: install.sh [install|uninstall]" >&2
  exit 2
fi

# --- Where things live -------------------------------------------------------------------------

# This script's own directory, wherever it was started from (the TUI runs it with the plugin root as its
# working directory, a person from anywhere): the plugin's mods/ and reference/ sit next to it, and the
# agent note and the re-clone instruction name it.
SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd) || fail "cannot tell where this script is ($0)"
export SCRIPT_DIR

# Herdr home: HERDR_APP_HOME when set (made absolute, the script may run from any directory),
# otherwise Herdr desktop's default.
if [ -n "${HERDR_APP_HOME:-}" ]; then HERDR_HOME="$HERDR_APP_HOME"; else HERDR_HOME="${HOME:-}/.config/herdr-app"; fi
case "$HERDR_HOME" in
  /*) ;;
  *) HERDR_HOME=$(cd "$HERDR_HOME" 2>/dev/null && pwd) || HERDR_HOME="$PWD/$HERDR_HOME" ;;
esac

command -v herdr-app > /dev/null 2>&1 || fail "herdr-app is not on PATH: install Herdr desktop (0.1.20 or newer) or add it to PATH"
[ -d "$HERDR_HOME" ] || fail "Herdr home $HERDR_HOME does not exist (HERDR_APP_HOME): start Herdr desktop once, or point HERDR_APP_HOME at its home"

# --- What gets patched -------------------------------------------------------------------------

STOCK_MOD_JS="$HERDR_HOME/mods/spaces/main.js"
STOCK_LAYOUT="$HERDR_HOME/layouts/main.json"
CLONE_MOD_NAME=my-spaces
CLONE_DIR="$HERDR_HOME/mods/$CLONE_MOD_NAME"
CLONE_JS="$CLONE_DIR/main.js"
CLONE_LAYOUT_NAME=my-layout
CLONE_LAYOUT="$HERDR_HOME/layouts/$CLONE_LAYOUT_NAME.json"
NOTES_FILE="$HERDR_HOME/AGENTS.local.md"

# The plugin's own files: the flow the spaces clone imports as ./space-folder.js, and the decision
# module both that flow and the plugin's own overlay mod (mods/space-folder below) import as
# ./logic.js.
PLUGIN_HELPER_DIR="$SCRIPT_DIR/mods/my-spaces"
PLUGIN_OVERLAY_DIR="$SCRIPT_DIR/mods/space-folder"
PLUGIN_FLOW="$PLUGIN_HELPER_DIR/space-folder.js"
PLUGIN_LOGIC="$PLUGIN_OVERLAY_DIR/logic.js"
CLONE_HELPERS="space-folder.js logic.js"
# The plugin's own mod (not a clone): what cmd-n opens. The four files land in mods/space-folder
# together — the flow and the decision module are the very files the sidebar clone gets, so the two
# entry points cannot drift apart.
OVERLAY_MOD_NAME=space-folder
OVERLAY_DIR="$HERDR_HOME/mods/$OVERLAY_MOD_NAME"
OVERLAY_FILES="mod.json main.js logic.js space-folder.js"
REFERENCE_CLONE_JS="$SCRIPT_DIR/reference/spaces.main.js"

# plugin_helper NAME: the plugin's file installed as NAME (in the spaces clone and/or the overlay
# mod): the flow and the decision module both carry, the overlay's view and manifest.
plugin_helper() {
  case "$1" in
    space-folder.js) echo "$PLUGIN_FLOW" ;;
    logic.js) echo "$PLUGIN_LOGIC" ;;
    mod.json | main.js) echo "$PLUGIN_OVERLAY_DIR/$1" ;;
    *) fail "internal error: unknown helper $1" ;;
  esac
}

# The sidebar edit: two whole-line anchors of the stock spaces/main.js (l.8 and l.566 on 0.1.20),
# each occurring exactly once. The clone gains an import of the flow helper, and the header "+"
# handler's run("space.new") becomes a call of newSpace() — everything else (the guard, the picker,
# the command's arguments) lives in the helpers. Matched with grep -xFc and applied with $0 == in
# awk, so no escaping. The per-machine entry points of the same file run
# run("space.new", { machine: ... }) on their own lines and are never touched.
export MOD_ANCHOR_IMPORT='import { spaces, machines, panes, run, openOverlay, exec, hc, theme, shared, setShared, watchFolder, window, layout } from "herdr";'
export MOD_ANCHOR_PLUS='          .on_click(() => run("space.new")).child(svg("mods/workspace-chrome/plus.svg").size(14))))'
export MOD_INSERT_IMPORT='import { newSpace } from "./space-folder.js";'
export MOD_REPLACEMENT_PLUS='          .on_click(() => newSpace()).child(svg("mods/workspace-chrome/plus.svg").size(14))))'
# The spaces block of the stock main layout (and of a clone of it) keeps its id ("spaces") and only
# points at the mod clone. Herdr re-serialises cloned layouts, so never anchor on more than this line.
# shellcheck disable=SC2089  # the quotes are data for awk's ENVIRON, never re-parsed by the shell
export LAYOUT_ANCHOR='"mod": "spaces"'
# shellcheck disable=SC2089  # the quotes are data for awk's ENVIRON, never re-parsed by the shell
export LAYOUT_REPLACEMENT='"mod": "my-spaces"'
# The direction of the layout edit: install points the block at the clone, uninstall back at the
# stock mod.
LAYOUT_FROM="$LAYOUT_ANCHOR" LAYOUT_TO="$LAYOUT_REPLACEMENT"
# shellcheck disable=SC2090  # consumed through awk's ENVIRON, so the quotes survive as data
export LAYOUT_FROM LAYOUT_TO
export NOTE_START='<!-- space-folder start -->'
export NOTE_END='<!-- space-folder end -->'

# Scratch space for Herdr output, patched files and backups: outside the Herdr home, which Herdr watches.
WORK_DIR=$(mktemp -d "${TMPDIR:-/tmp}/herdr-space-folder.XXXXXX") || fail "cannot create a temporary directory"
trap '[ "$KEEP_WORK_DIR" = 1 ] || rm -rf "$WORK_DIR"' EXIT
# An interrupt (Ctrl-C, SIGTERM, a closed terminal) rolls back like a failure: Herdr keeps the last working version.
trap 'fail "interrupted, rolling back"' INT TERM HUP

# The plugin folder must be whole: its files are what gets installed.
for f in $CLONE_HELPERS $OVERLAY_FILES; do
  [ -f "$(plugin_helper "$f")" ] || fail "the plugin's file $(plugin_helper "$f") is missing: the plugin folder is incomplete, re-install it"
done
[ -f "$REFERENCE_CLONE_JS" ] || fail "the plugin's file reference/spaces.main.js is missing: the plugin folder is incomplete, re-install it"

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

# check_mod DIR: Herdr's own mod check. Judged by the exit code only: a WARN line on stderr is normal.
check_mod() {
  run_herdr check "$1"
  cat "$WORK_DIR/out"
  [ "$HERDR_RC" -eq 0 ] || fail "Herdr's check of $1 failed (herdr-app check exited $HERDR_RC): $(oneline "$WORK_DIR/out") $(oneline "$WORK_DIR/err"). To rebuild the clone from the current stock mod, remove $1 and re-run this install"
}

# show_status: print Herdr's status; a failing status is a failing run.
show_status() {
  herdr_status
  [ "$HERDR_RC" -eq 0 ] || fail "Herdr's status failed (herdr-app status exited $HERDR_RC): $(oneline "$WORK_DIR/out") $(oneline "$WORK_DIR/err")"
  cat "$WORK_DIR/out"
}

# --- Herdr's view ------------------------------------------------------------------------------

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

# ensure_layout_shown: this run created or patched something, so Herdr must show the layout clone.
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

# recorded_version FILE: the Herdr version a clone was made from (cloned_from.version). Read without
# jq; works for pretty-printed and single-line JSON: the first "version" after the first "cloned_from"
# (on that line only the text from "cloned_from" on counts, another "version" may precede it).
recorded_version() {
  awk '
    {
      if (!seen) {
        i = index($0, "\"cloned_from\"")
        if (!i) next
        seen = 1
        rest = substr($0, i)
      } else rest = $0
      j = index(rest, "\"version\"")
      if (!j) next
      rest = substr(rest, j + length("\"version\""))
      sub(/^[^:]*:/, "", rest)
      sub(/[ \t]*[},].*$/, "", rest)
      gsub(/[ \t"]/, "", rest)
      print rest
      exit
    }' "$1" 2>/dev/null
}

# version_check: the layout clone was made from the stock layout of some Herdr version. Herdr never
# updates clones, so after an update the clone may lack what the stock layout gained: say how to
# re-clone it. Nothing is re-cloned here (manual layout edits must survive).
version_check() {
  local recorded current
  [ -f "$CLONE_LAYOUT" ] || return 0
  recorded=$(recorded_version "$CLONE_LAYOUT")
  if [ -z "$recorded" ]; then
    echo "note: cannot read cloned_from.version in $CLONE_LAYOUT, the layout clone version check is skipped"
    return 0
  fi
  run_herdr --version
  current=$(head -n 1 "$WORK_DIR/out")
  if [ "$HERDR_RC" -ne 0 ] || [ -z "$current" ]; then
    echo "note: Herdr's version is unavailable (herdr-app --version exited $HERDR_RC), the layout clone version check is skipped"
    return 0
  fi
  current=${current#herdr-app }
  [ "$current" = "$recorded" ] && return 0
  cat <<EOF
note: Herdr $current is running, but $CLONE_LAYOUT was cloned from Herdr $recorded.
      The stock layout may have changed since. To re-clone it (manual edits of my-layout are not
      kept; copy them over afterwards):
        herdr-app do layout.switch '{"name":"main"}'
        mv "$CLONE_LAYOUT" "$CLONE_LAYOUT.old-\$(date +%Y%m%d-%H%M%S)"
        bash "$SCRIPT_DIR/install.sh" install
      (install clones main as my-layout again, re-applies the spaces-block edit and shows it; the
        edits of files-drag and branch-switch, if they are installed, need their own install
        afterwards. Or, by hand: herdr-app do layout.clone '{"name":"main","as":"my-layout"}' once
        the old clone is gone, then re-run install.)
EOF
}

# --- The edits ---------------------------------------------------------------------------------

# count_lines_with TEXT FILE: number of lines of FILE containing the fixed string TEXT (0 when none
# or FILE cannot be read).
count_lines_with() {
  local n
  n=$(grep -cF -- "$1" "$2" 2>/dev/null) || n=0
  printf '%s\n' "${n:-0}"
}

# count_whole_lines LINE FILE: number of lines of FILE that are exactly LINE (0 when none or FILE
# cannot be read).
count_whole_lines() {
  local n
  n=$(grep -xFc -- "$1" "$2" 2>/dev/null) || n=0
  printf '%s\n' "${n:-0}"
}

# require_anchor COUNT TEXT FILE: COUNT (count_lines_with or count_whole_lines) must find TEXT on
# exactly one line of FILE, or the script refuses.
require_anchor() {
  local n
  [ -f "$3" ] || fail "$3 not found: it is the stock file this script patches a clone of"
  n=$("$1" "$2" "$3")
  if [ "$n" -eq 0 ]; then
    fail "anchor not found in $3 ($2): Herdr's stock file changed, this script needs a new anchor. Nothing was patched"
  elif [ "$n" -ne 1 ]; then
    fail "anchor found $n times in $3 ($2): refusing to patch, the edit would not be unique. Nothing was patched"
  fi
}

# require_line LINE FILE / require_text TEXT FILE: the same for a whole line (the sidebar edit's
# anchors) or for a string anywhere on a line (the layout edit's).
require_line() { require_anchor count_whole_lines "$1" "$2"; }
require_text() { require_anchor count_lines_with "$1" "$2"; }

# require_mod_anchors FILE: the stock spaces mod (or a clone of it) has both anchors, once each.
require_mod_anchors() {
  require_line "$MOD_ANCHOR_IMPORT" "$1"
  require_line "$MOD_ANCHOR_PLUS" "$1"
}

# clone_js_state FILE: stock, patched or other, by whole lines of a spaces clone's main.js.
clone_js_state() {
  local f="$1"
  if [ "$(count_whole_lines "$MOD_INSERT_IMPORT" "$f")" -eq 1 ] && [ "$(count_whole_lines "$MOD_REPLACEMENT_PLUS" "$f")" -eq 1 ] \
     && [ "$(count_whole_lines "$MOD_ANCHOR_PLUS" "$f")" -eq 0 ]; then
    echo patched
  elif [ "$(count_whole_lines "$MOD_ANCHOR_IMPORT" "$f")" -eq 1 ] && [ "$(count_whole_lines "$MOD_ANCHOR_PLUS" "$f")" -eq 1 ] \
       && [ "$(count_whole_lines "$MOD_INSERT_IMPORT" "$f")" -eq 0 ] && [ "$(count_whole_lines "$MOD_REPLACEMENT_PLUS" "$f")" -eq 0 ]; then
    echo stock
  else
    echo other
  fi
}

# patch_mod SRC DST: DST is the stock spaces mod with the two edits: the flow-helper import after the
# stock herdr import, and the header "+" handler's stock command swapped for the newSpace() call.
# The strings go in through ENVIRON (not -v), so they are taken literally.
patch_mod() {
  awk '
    $0 == ENVIRON["MOD_ANCHOR_PLUS"]   { print ENVIRON["MOD_REPLACEMENT_PLUS"]; next }
    { print }
    $0 == ENVIRON["MOD_ANCHOR_IMPORT"] { print ENVIRON["MOD_INSERT_IMPORT"] }
  ' "$1" > "$2"
}

# compute_patched_clone SRC: the edit of SRC (a stock spaces main.js) in $WORK_DIR/clone-main.js,
# verified. On Herdr 0.1.20 the result is known byte for byte; a later stock mod gets the same edits.
compute_patched_clone() {
  require_mod_anchors "$1"
  patch_mod "$1" "$WORK_DIR/clone-main.js" || fail "could not compute the patched spaces clone"
  [ "$(count_whole_lines "$MOD_ANCHOR_PLUS" "$WORK_DIR/clone-main.js")" -eq 0 ] || fail "internal error: the stock click handler is still in the patched clone, nothing was written"
  [ "$(count_whole_lines "$MOD_REPLACEMENT_PLUS" "$WORK_DIR/clone-main.js")" -eq 1 ] || fail "internal error: the patched click handler is not unique in the patched clone, nothing was written"
  [ "$(count_whole_lines "$MOD_INSERT_IMPORT" "$WORK_DIR/clone-main.js")" -eq 1 ] || fail "internal error: the flow import is not unique in the patched clone, nothing was written"
  [ "$(count_whole_lines "$MOD_ANCHOR_IMPORT" "$WORK_DIR/clone-main.js")" -eq 1 ] || fail "internal error: the stock herdr import is not unique in the patched clone, nothing was written"
  if ! cmp -s "$WORK_DIR/clone-main.js" "$REFERENCE_CLONE_JS"; then
    echo "note: the stock spaces mod is not Herdr 0.1.20's; the edit was applied to the current one"
  fi
}

# patch_layout SRC DST: DST is SRC with the spaces block's "mod" pointed at the clone: every line
# containing LAYOUT_FROM gets it replaced by LAYOUT_TO.
patch_layout() {
  awk '{
    i = index($0, ENVIRON["LAYOUT_FROM"])
    if (i) $0 = substr($0, 1, i - 1) ENVIRON["LAYOUT_TO"] substr($0, i + length(ENVIRON["LAYOUT_FROM"]))
    print
  }' "$1" > "$2"
}

# compute_patched_layout SRC: the layout edit of SRC in $WORK_DIR/my-layout.json, verified.
compute_patched_layout() {
  require_text "$LAYOUT_FROM" "$1"
  patch_layout "$1" "$WORK_DIR/my-layout.json" || fail "could not compute the patched layout"
  [ "$(count_lines_with "$LAYOUT_FROM" "$WORK_DIR/my-layout.json")" -eq 0 ] || fail "internal error: $LAYOUT_FROM is still in the patched layout, nothing was written"
  [ "$(count_lines_with "$LAYOUT_TO" "$WORK_DIR/my-layout.json")" -eq 1 ] || fail "internal error: $LAYOUT_TO is not unique in the patched layout, nothing was written"
}

# --- The pieces of an install ------------------------------------------------------------------

# clone_js_needs_patch: true when the spaces clone's main.js is missing or still the stock mod.
clone_js_needs_patch() { [ ! -f "$CLONE_JS" ] || [ "$(clone_js_state "$CLONE_JS")" = stock ]; }

# helpers_needed: true when the clone is missing or one of its helper files is missing or differs.
helpers_needed() {
  local h
  [ -d "$CLONE_DIR" ] || return 0
  for h in $CLONE_HELPERS; do
    cmp -s "$CLONE_DIR/$h" "$(plugin_helper "$h")" || return 0
  done
  return 1
}

# layout_patched: true when the spaces block of my-layout points at the clone.
layout_patched() { [ -f "$CLONE_LAYOUT" ] && [ "$(count_lines_with "$LAYOUT_REPLACEMENT" "$CLONE_LAYOUT")" -eq 1 ]; }

# stage_helpers: for every helper file of the clone that differs from the plugin's, keep a copy of what
# is there (a clone that existed before this run; a fresh one is covered by CREATED_CLONE) and stage
# the plugin's file in $WORK_DIR.
stage_helpers() {
  local helper
  for helper in $CLONE_HELPERS; do
    cmp -s "$CLONE_DIR/$helper" "$(plugin_helper "$helper")" && continue
    if [ "$CREATED_CLONE" != 1 ]; then
      if [ -f "$CLONE_DIR/$helper" ]; then
        cp "$CLONE_DIR/$helper" "$WORK_DIR/clone-$helper.bak" || fail "could not back up $CLONE_DIR/$helper"
        HELPERS_BEFORE="$HELPERS_BEFORE$helper=present "
      else
        HELPERS_BEFORE="$HELPERS_BEFORE$helper=absent "
      fi
    fi
    cp "$(plugin_helper "$helper")" "$WORK_DIR/clone-$helper" || fail "could not stage $helper"
  done
}

# write_helpers: put the staged helper files into the clone, each through its own hidden temporary file.
write_helpers() {
  local helper
  for helper in $CLONE_HELPERS; do
    [ -f "$WORK_DIR/clone-$helper" ] || continue
    replace_file "$WORK_DIR/clone-$helper" "$CLONE_DIR/$helper" || fail "could not write $CLONE_DIR/$helper"
  done
}

# overlay_ok: true when mods/space-folder holds the plugin's files, byte for byte (nothing else is
# required: Herdr adds its generated files to any folder it loads).
overlay_ok() {
  local f
  [ -d "$OVERLAY_DIR" ] || return 1
  for f in $OVERLAY_FILES; do
    cmp -s "$OVERLAY_DIR/$f" "$(plugin_helper "$f")" || return 1
  done
  return 0
}

# stage_overlay: assemble the plugin's own mod in $WORK_DIR/overlay from the plugin's files, plus
# whatever Herdr generated inside an existing folder (those files survive a replace).
stage_overlay() {
  local f e
  rm -rf "$WORK_DIR/overlay"
  mkdir "$WORK_DIR/overlay" || fail "could not assemble the $OVERLAY_MOD_NAME mod"
  for f in $OVERLAY_FILES; do
    cp "$(plugin_helper "$f")" "$WORK_DIR/overlay/$f" || fail "could not copy the plugin's $f"
    cmp -s "$WORK_DIR/overlay/$f" "$(plugin_helper "$f")" || fail "could not copy the plugin's $f"
  done
  if [ -d "$OVERLAY_DIR" ]; then
    for e in "$OVERLAY_DIR"/* "$OVERLAY_DIR"/.[!.]* "$OVERLAY_DIR"/..?*; do
      [ -e "$e" ] || continue
      case "${e##*/}" in mod.json | main.js | logic.js | space-folder.js) continue ;; esac
      cp -R "$e" "$WORK_DIR/overlay/" || fail "could not keep $e while replacing the $OVERLAY_MOD_NAME mod"
    done
  fi
}

# place_overlay: the assembled mod goes into mods/ in one go, through a hidden name Herdr ignores; a
# previous folder is set aside until the run is over (rollback-able, like every change).
place_overlay() {
  TEMP_DIR="$HERDR_HOME/mods/.$OVERLAY_MOD_NAME.$$.tmp"
  rm -rf "$TEMP_DIR"
  mv "$WORK_DIR/overlay" "$TEMP_DIR" || fail "could not move the $OVERLAY_MOD_NAME mod into $HERDR_HOME/mods"
  if [ -e "$OVERLAY_DIR" ]; then
    OVERLAY_ASIDE="$HERDR_HOME/mods/.$OVERLAY_MOD_NAME.$$.old"
    mv "$OVERLAY_DIR" "$OVERLAY_ASIDE" || fail "could not set the previous $OVERLAY_MOD_NAME mod aside"
  else
    CREATED_OVERLAY=1
  fi
  mv "$TEMP_DIR" "$OVERLAY_DIR" || fail "could not move the $OVERLAY_MOD_NAME mod into place"
  TEMP_DIR=""
}

# --- The agent note ----------------------------------------------------------------------------

# with_script_dir: copy stdin to stdout with every @@SCRIPT_DIR@@ replaced by the script's own directory.
# ENVIRON (not awk -v): a path is taken literally, backslashes and ampersands included.
with_script_dir() {
  awk -v p='@@SCRIPT_DIR@@' '{ while ((i = index($0, p)) > 0) $0 = substr($0, 1, i - 1) ENVIRON["SCRIPT_DIR"] substr($0, i + length(p)); print }'
}

# same_ending SRC DST: DST was written line by line without a final newline; give it one when SRC has one.
same_ending() { [ -n "$(tail -c 1 "$1")" ] || printf '\n' >> "$2"; }

# note_failed: the note could not be appended. The install is done and verified by Herdr, so this does
# not undo it; the notes file is put back as it was, and the run fails.
note_failed() {
  if [ -z "$NOTE_BACKUP" ]; then
    rm -f "$NOTES_FILE"
  else
    restore_file "$NOTE_BACKUP" "$NOTES_FILE"
  fi
  NOTE_CHANGED=0 NOTE_BACKUP=""
  printf 'install.sh: error: could not append the note to %s\n' "$NOTES_FILE" >&2
  exit 1
}

# write_note: append the marked block to the agent's notes once; never rewrite the file.
write_note() {
  if [ -f "$NOTES_FILE" ] && grep -qF "$NOTE_START" "$NOTES_FILE"; then
    return 0
  fi
  if [ -f "$NOTES_FILE" ]; then
    cp "$NOTES_FILE" "$WORK_DIR/AGENTS.local.md.bak" || note_failed
    NOTE_BACKUP="$WORK_DIR/AGENTS.local.md.bak"
  else
    NOTE_BACKUP=""
  fi
  NOTE_CHANGED=1
  {
    [ -f "$NOTES_FILE" ] && [ -s "$NOTES_FILE" ] && printf '\n'
    cat <<'NOTE' | with_script_dir
<!-- space-folder start -->
## Spaces sidebar: the "+" asks for a folder (space-folder)

- `mods/my-spaces` is a clone of the stock `spaces` mod with two small edits in `main.js`: an import
  of `./space-folder.js` and the header "+" handler's `run("space.new")` swapped for `newSpace()`.
  Everything else lives in the files the installer puts next to it: `space-folder.js` (the flow: a
  local focused space opens the OS folder picker `pickFolder`, confirm button "Create space"; the
  chosen folder goes to the stock `space.new` command with every other argument default, so the
  space's terminals start there, the Files panel shows it, it names itself after the repo or folder,
  and it is shown and focused at once; a cancelled picker creates nothing) and `logic.js` (the
  machine-guard and command-argument decisions, dependency-free, tested with node --test). A focused
  space on a remote machine keeps today's behavior: the plain stock command, no dialog.
- `layouts/my-layout.json` has its spaces block pointed at the clone (`"mod": "my-spaces"`). The
  layout is shared with files-drag and branch-switch, whose blocks this plugin leaves alone.
- Both clones belong to the user: Herdr never updates them. The clone was made by Herdr's own
  `mod.clone`, which the script re-runs after checking it is missing.
- Install (idempotent): `bash "@@SCRIPT_DIR@@/install.sh"`, or with the TUI plugin installed
  `herdr plugin action invoke space-folder.install`. The path is the script's own directory: the
  `space-folder` folder of a clone of `ablinovsibset-spec/herdr-plugins`, or the installed plugin
  directory; after a plugin update or reinstall it may change (`herdr plugin list`).
- Uninstall (returns the spaces block to the stock `spaces` mod, deletes `mods/my-spaces` and this
  block; `my-layout` and the other plugins' blocks stay):
  `bash "@@SCRIPT_DIR@@/install.sh" uninstall`, or `herdr plugin action invoke space-folder.uninstall`.
- If the script says the anchor was not found, Herdr's stock mod or layout changed: the script needs
  a new anchor. Do not patch stock files (Herdr rewrites them on every start).
- Rollback without uninstall: `herdr-app do layout.switch '{"name":"main"}'` (or Herdr's
  `ctrl-alt-shift-escape`). The mod stays installed there, so the sidebar keeps asking for a folder.
<!-- space-folder end -->
NOTE
  } >> "$NOTES_FILE" || note_failed
  NOTE_CHANGED=0 NOTE_BACKUP=""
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

# --- How the modes end -------------------------------------------------------------------------

# finish_run: the install is done and verified by Herdr. From here on a failure must not undo the
# work (the changes are forgotten), then the agent note is written.
finish_run() {
  forget_changes
  write_note
}

# --- install -----------------------------------------------------------------------------------

install_space_folder() {
  local need_js=0 need_helpers=0 need_layout=0 need_overlay=0 did_work=0

  # What is in place, by the files this plugin owns (never by a folder's listing: Herdr adds files).
  if [ -d "$CLONE_DIR" ]; then
    [ -f "$CLONE_JS" ] || fail "$CLONE_JS is missing: mods/$CLONE_MOD_NAME is not a working clone. Remove the folder and re-run install"
    [ "$(clone_js_state "$CLONE_JS")" != other ] || fail "$CLONE_JS is neither the stock mod nor this plugin's edit: remove the mods/$CLONE_MOD_NAME folder and re-run install (nothing was written)"
  fi
  clone_js_needs_patch && need_js=1
  helpers_needed && need_helpers=1
  layout_patched || need_layout=1
  overlay_ok || need_overlay=1
  [ "$need_js$need_helpers$need_layout$need_overlay" = "0000" ] || did_work=1

  if [ "$did_work" = 0 ]; then
    # Everything is in place: change nothing, switch nothing.
    echo "already installed: mods/$CLONE_MOD_NAME, mods/$OVERLAY_MOD_NAME and layouts/$CLONE_LAYOUT_NAME.json are in place, nothing to do"
  else
    pre_flight
    # Validate the anchors on the stock sources before creating anything.
    if [ "$need_js" = 1 ]; then require_mod_anchors "$STOCK_MOD_JS"; fi
    if [ "$need_layout" = 1 ]; then require_text "$LAYOUT_ANCHOR" "$STOCK_LAYOUT"; fi

    if [ ! -d "$CLONE_DIR" ]; then
      CREATED_CLONE=1
      herdr_clone mod spaces "$CLONE_MOD_NAME"
    fi
    if [ ! -f "$CLONE_LAYOUT" ]; then
      CREATED_LAYOUT=1
      SHOWN_CHANGED=1 # layout.clone shows the clone
      herdr_clone layout main "$CLONE_LAYOUT_NAME"
    fi
    [ -f "$CLONE_JS" ] || fail "Herdr did not create $CLONE_JS"
    [ -f "$CLONE_LAYOUT" ] || fail "Herdr did not create $CLONE_LAYOUT"

    # Compute every edit outside the Herdr home and validate it before anything is replaced.
    if [ "$need_js" = 1 ]; then
      compute_patched_clone "$CLONE_JS"
      [ "$CREATED_CLONE" = 1 ] || cp "$CLONE_JS" "$WORK_DIR/clone-main.js.bak" || fail "could not back up $CLONE_JS"
    fi
    if [ "$need_helpers" = 1 ]; then stage_helpers; fi
    if [ "$need_overlay" = 1 ]; then stage_overlay; fi
    if [ "$need_layout" = 1 ]; then
      compute_patched_layout "$CLONE_LAYOUT"
      [ "$CREATED_LAYOUT" = 1 ] || cp "$CLONE_LAYOUT" "$WORK_DIR/my-layout.json.bak" || fail "could not back up $CLONE_LAYOUT"
    fi

    # Write atomically. The clone's helpers go in before its main.js, which imports them: a load whose
    # relative import is missing fails (Herdr keeps the previous version and lists the error).
    write_helpers
    if [ "$need_js" = 1 ]; then
      PATCHED_CLONE=1
      replace_file "$WORK_DIR/clone-main.js" "$CLONE_JS" || fail "could not write $CLONE_JS"
    fi
    if [ "$need_overlay" = 1 ]; then place_overlay; fi
    if [ "$need_layout" = 1 ]; then
      PATCHED_LAYOUT=1
      replace_file "$WORK_DIR/my-layout.json" "$CLONE_LAYOUT" || fail "could not write $CLONE_LAYOUT"
    fi
    echo "installed: the sidebar \"+\" asks for a folder for the new space (layout $CLONE_LAYOUT_NAME)"
  fi

  # Herdr's own word on the result, in both paths: both mods checked (exit code only), then the
  # status, then a note when the layout clone is older than the running Herdr.
  check_mod "$CLONE_DIR"
  check_mod "$OVERLAY_DIR"
  show_status
  version_check
  # This run did some work: the user must end on the clone, even when only the mod was repaired.
  if [ "$did_work" = 1 ]; then ensure_layout_shown; fi
  finish_run
}

# --- uninstall ---------------------------------------------------------------------------------
# Return what install changed, nothing else: the spaces block of my-layout goes back to the stock
# mod (only while it points at the clone), the mod folder and the agent note go. my-layout and
# my-files may belong to files-drag: never re-created, never switched away from.

uninstall_space_folder() {
  local need_layout=0 need_clone=0 need_overlay=0 need_note=0 did_work=0 done=""

  if [ -f "$CLONE_LAYOUT" ] && [ "$(count_lines_with "$LAYOUT_REPLACEMENT" "$CLONE_LAYOUT")" -gt 0 ]; then need_layout=1; fi
  [ -e "$CLONE_DIR" ] && need_clone=1
  [ -e "$OVERLAY_DIR" ] && need_overlay=1
  if [ -f "$NOTES_FILE" ] && grep -qF "$NOTE_START" "$NOTES_FILE"; then need_note=1; fi
  [ "$need_layout$need_clone$need_overlay$need_note" = "0000" ] || did_work=1

  pre_flight
  if [ "$did_work" = 0 ]; then
    echo "nothing to uninstall: neither mods/$CLONE_MOD_NAME, mods/$OVERLAY_MOD_NAME, its spaces block nor the note is in $HERDR_HOME"
  else
    # Compute every edit outside the Herdr home and validate it before anything is replaced.
    if [ "$need_layout" = 1 ]; then
      LAYOUT_FROM="$LAYOUT_REPLACEMENT" LAYOUT_TO="$LAYOUT_ANCHOR"
      compute_patched_layout "$CLONE_LAYOUT"
      cp "$CLONE_LAYOUT" "$WORK_DIR/my-layout.json.bak" || fail "could not back up $CLONE_LAYOUT"
    fi
    if [ "$need_note" = 1 ]; then
      if [ "$(count_lines_with "$NOTE_START" "$NOTES_FILE")" -eq 1 ] && [ "$(count_lines_with "$NOTE_END" "$NOTES_FILE")" -eq 1 ] \
         && remove_note "$NOTES_FILE" "$WORK_DIR/AGENTS.local.md"; then
        same_ending "$NOTES_FILE" "$WORK_DIR/AGENTS.local.md"
        cp "$NOTES_FILE" "$WORK_DIR/AGENTS.local.md.bak" || fail "could not back up $NOTES_FILE"
      else
        echo "cannot find this plugin's block in $NOTES_FILE (from $NOTE_START to $NOTE_END): remove it by hand"
        need_note=0
      fi
    fi

    # Write. The layout first (it points at the folder), then the folder, set aside until the run is
    # over, then the note.
    if [ "$need_layout" = 1 ]; then
      REMOVED_LAYOUT_REF=1
      replace_file "$WORK_DIR/my-layout.json" "$CLONE_LAYOUT" || fail "could not write $CLONE_LAYOUT"
      done="$done the spaces block of layouts/$CLONE_LAYOUT_NAME.json points at spaces again,"
    fi
    if [ "$need_clone" = 1 ]; then
      CLONE_ASIDE="$HERDR_HOME/mods/.$CLONE_MOD_NAME.$$.old"
      mv "$CLONE_DIR" "$CLONE_ASIDE" || { CLONE_ASIDE=""; fail "could not remove $CLONE_DIR"; }
      done="$done mods/$CLONE_MOD_NAME is removed,"
    fi
    if [ "$need_overlay" = 1 ]; then
      OVERLAY_ASIDE="$HERDR_HOME/mods/.$OVERLAY_MOD_NAME.$$.old"
      mv "$OVERLAY_DIR" "$OVERLAY_ASIDE" || { OVERLAY_ASIDE=""; fail "could not remove $OVERLAY_DIR"; }
      done="$done mods/$OVERLAY_MOD_NAME is removed,"
    fi
    if [ "$need_note" = 1 ]; then
      NOTE_CHANGED=1 NOTE_BACKUP="$WORK_DIR/AGENTS.local.md.bak"
      replace_file "$WORK_DIR/AGENTS.local.md" "$NOTES_FILE" || fail "could not write $NOTES_FILE"
      done="$done the agent note is removed,"
    fi
    echo "uninstalled:${done%,}"
  fi
  show_status
  forget_changes
}

# --- main --------------------------------------------------------------------------------------
case "$MODE" in
  install) install_space_folder ;;
  uninstall) uninstall_space_folder ;;
esac
