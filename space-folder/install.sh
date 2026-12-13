#!/usr/bin/env bash
# space-folder (a plugin of ablinovsibset-spec/herdr-plugins): the "+" of the Herdr desktop spaces
# sidebar asks which folder the new space lives in, instead of always taking the focused terminal's
# working directory. Both sidebar renderers are patched — the standalone `spaces` mod (layouts in the
# 0.1.18 style) and the `sheet-side` mod (the sidebar of the stock main layout since 0.1.20) — with
# the same flow and machine guard, differing only in the anchors.
#
# Usage: install.sh [install|uninstall]
#   install    (default) clone the sidebar renderer the layout to patch references and the layout
#              itself through Herdr (the shown stock layout becomes my-layout), patch the renderer
#              clone's new-space button to open the OS folder picker, show the cloned layout
#              (idempotent; a layout referencing neither renderer gets no sidebar patch and a clear
#              report)
#   uninstall  return the sidebar block of my-layout to the stock renderer, delete mods/my-spaces
#              and mods/my-sheet-side and the agent note; a my-layout this plugin created also stops
#              being shown (the layout it was cloned from is shown again)
#   --help     show this help
# Works with HERDR_APP_HOME when set, otherwise ~/.config/herdr-app. Bash 3.2 + BSD awk/grep/sed only.

set -u

# --- Rollback state ----------------------------------------------------------------------------
# What this run has changed in the Herdr home so far. Set right BEFORE each change, so a failure in
# the middle of a change still restores a sane state. Herdr keeps working on the last working version.
CREATED_CLONE=0      # this run cloned the renderer mod (mods/my-spaces or mods/my-sheet-side)
CREATED_LAYOUT=0     # this run cloned layouts/my-layout.json
PATCHED_CLONE=0      # this run replaced the clone's main.js (backup: $WORK_DIR/clone-main.js.bak)
HELPERS_BEFORE=""    # this run wrote the clone's helper files: "name=present|absent ..." for each
PATCHED_LAYOUT=0     # this run replaced layouts/my-layout.json (backup: $WORK_DIR/my-layout.json.bak)
NOTE_CHANGED=0       # this run appended the note to AGENTS.local.md, or uninstall removed the block
NOTE_BACKUP=""       # the notes file as it was before that ("" while NOTE_CHANGED is 1: it did not exist)
REMOVED_LAYOUT_REF=0 # uninstall: this run returned the sidebar block to the stock renderer (backup as above)
CLONE_ASIDES=""      # uninstall: the clone folders moved to mods/.name.$$.old (a list of names)
TEMP_FILE=""         # a hidden temporary file in the Herdr home on its way onto a target (replace_file)
KEEP_WORK_DIR=0      # a rollback could not restore a backup: keep $WORK_DIR (and the backup) for the person
SHOWN_BEFORE=""      # the layout Herdr showed before this run
SHOWN_CHANGED=0      # this run switched the shown layout (layout.clone switches too; uninstall switches back)
SHOWN_TO=""          # the layout this run switched to (rollback: only when it differs from SHOWN_BEFORE)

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
  [ "$((CREATED_CLONE + CREATED_LAYOUT + PATCHED_CLONE + PATCHED_LAYOUT + SHOWN_CHANGED + NOTE_CHANGED + REMOVED_LAYOUT_REF))" -ne 0 ]
}

# rollback: best-effort restore of everything this run changed; never fails itself. The shown layout
# goes back first, so nothing on screen refers to a mod that is about to disappear.
rollback() {
  local item name state
  if ! any_change && [ -z "$TEMP_FILE$HELPERS_BEFORE" ]; then
    return 0
  fi
  echo "rolling back: restoring $HERDR_HOME to the state before this run" >&2
  if [ "$SHOWN_CHANGED" = 1 ]; then
    if [ -z "$SHOWN_BEFORE" ]; then
      echo "rollback: the layout shown before this run is unknown; check 'herdr-app status' and switch if needed" >&2
    elif [ "$SHOWN_BEFORE" != "$SHOWN_TO" ] && ! herdr-app 'do' layout.switch "{\"name\":\"$SHOWN_BEFORE\"}" >/dev/null 2>&1; then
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
  if [ -n "$CLONE_ASIDES" ]; then
    for name in $CLONE_ASIDES; do
      rm -rf "$HERDR_HOME/mods/$name"
      mv "$HERDR_HOME/mods/.$name.$$.old" "$HERDR_HOME/mods/$name" \
        || echo "rollback: the $name clone is kept at $HERDR_HOME/mods/.$name.$$.old; move it back to $HERDR_HOME/mods/$name" >&2
    done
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
  for name in $CLONE_ASIDES; do
    rm -rf "$HERDR_HOME/mods/.$name.$$.old" 2>/dev/null
  done
  CREATED_CLONE=0 CREATED_LAYOUT=0 PATCHED_CLONE=0 HELPERS_BEFORE="" PATCHED_LAYOUT=0
  NOTE_CHANGED=0 NOTE_BACKUP="" REMOVED_LAYOUT_REF=0 CLONE_ASIDES="" TEMP_FILE="" SHOWN_CHANGED=0 SHOWN_TO=""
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

  install    (default) Clone the sidebar renderer the layout to patch references and the layout
             itself through Herdr, patch the renderer clone's new-space button to ask which folder
             the new space lives in (the OS folder picker; the chosen folder goes to the stock
             space.new command with every other argument default, a cancelled picker creates nothing,
             a remote focused space keeps the plain stock command), and show the layout clone. When
             the app shows a stock layout (Herdr 0.1.20's main, whose sidebar is sheet-side), it is
             cloned as my-layout first and the app ends on the clone; a layout already using the
             renderer is edited in place. A layout referencing neither renderer (terminals, win98)
             gets no sidebar patch and a clear report. Re-running it changes nothing when everything
             is already in place.
  uninstall  Return the sidebar block of my-layout to the stock renderer, delete mods/my-spaces and
             mods/my-sheet-side and the agent note. my-layout itself and my-files (files-drag) are
             left alone; a my-layout this plugin's install created stops being shown — the layout it
             was cloned from is shown again.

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

CLONE_LAYOUT_NAME=my-layout
CLONE_LAYOUT="$HERDR_HOME/layouts/$CLONE_LAYOUT_NAME.json"
NOTES_FILE="$HERDR_HOME/AGENTS.local.md"

# The plugin's own files: the flow and the decision module a patched renderer clone imports as
# ./name.js. They sit in the plugin's mods/my-spaces folder (the folder of the first slice) and are
# the same two files for both renderers: the "+" flow and the machine guard are shared, not forked.
PLUGIN_HELPER_DIR="$SCRIPT_DIR/mods/my-spaces"
PLUGIN_FLOW="$PLUGIN_HELPER_DIR/space-folder.js"
PLUGIN_LOGIC="$PLUGIN_HELPER_DIR/logic.js"
CLONE_HELPERS="space-folder.js logic.js"

# The two sidebar renderers this plugin can patch, each with its own anchors. The standalone `spaces`
# mod is what layouts in the 0.1.18 style reference (like the my-layout of files-drag and
# branch-switch); the `sheet-side` mod renders all four parts of the sidebar the stock main layout
# uses since 0.1.20. Either mod edit is two whole-line anchors of the stock main.js — the flow
# helper's import goes in after the stock herdr import, and the new-space button's stock command
# becomes a call of newSpace(); the per-machine entry points of the same files run
# run("space.new", { machine: ... }) on their own lines and are never touched. Either layout edit is
# the sidebar block's reference to the renderer: a single "mod" line for spaces, and for sheet-side
# the three-line "mod"/"props"/"part" sequence of the spaces part — the "mod" line alone appears once
# per part, so the sequence as a whole is the anchor. Anchors are matched with grep -xFc and applied
# with $0 == in awk, so no escaping.
export SPACES_ANCHOR_IMPORT='import { spaces, machines, panes, run, openOverlay, exec, hc, theme, shared, setShared, watchFolder, window, layout } from "herdr";'
# shellcheck disable=SC2089  # the quotes are data for awk's ENVIRON and grep, never re-parsed by the shell
export SPACES_ANCHOR_PLUS='          .on_click(() => run("space.new")).child(svg("mods/workspace-chrome/plus.svg").size(14))))'
# shellcheck disable=SC2089  # the quotes are data for awk's ENVIRON and grep, never re-parsed by the shell
export SPACES_INSERT_IMPORT='import { newSpace } from "./space-folder.js";'
# shellcheck disable=SC2089  # the quotes are data for awk's ENVIRON and grep, never re-parsed by the shell
export SPACES_REPLACEMENT_PLUS='          .on_click(() => newSpace()).child(svg("mods/workspace-chrome/plus.svg").size(14))))'
# shellcheck disable=SC2089  # the quotes are data for awk's ENVIRON and grep, never re-parsed by the shell
export SPACES_LAYOUT_FROM='"mod": "spaces"'
# shellcheck disable=SC2089  # the quotes are data for awk's ENVIRON and grep, never re-parsed by the shell
export SPACES_LAYOUT_TO='"mod": "my-spaces"'
# shellcheck disable=SC2089  # the quotes are data for awk's ENVIRON and grep, never re-parsed by the shell
export SHEET_ANCHOR_IMPORT='import { agents, checking, keys, layout, openOverlay, props, run, spaces, theme, updates, window } from "herdr";'
# shellcheck disable=SC2089  # the quotes are data for awk's ENVIRON and grep, never re-parsed by the shell
export SHEET_ANCHOR_PLUS='        .child(this.button(t, "sheet-new-space", "plus", "New space", () => run("space.new"))))'
# shellcheck disable=SC2089  # the quotes are data for awk's ENVIRON and grep, never re-parsed by the shell
export SHEET_REPLACEMENT_PLUS='        .child(this.button(t, "sheet-new-space", "plus", "New space", () => newSpace())))'
# shellcheck disable=SC2089  # the quotes are data for awk's ENVIRON and grep, never re-parsed by the shell
export SHEET_REF='"mod": "sheet-side"'
# shellcheck disable=SC2089  # the quotes are data for awk's ENVIRON and grep, never re-parsed by the shell
export SHEET_SEQ_MOD='                "mod": "sheet-side",'
# shellcheck disable=SC2089  # the quotes are data for awk's ENVIRON and grep, never re-parsed by the shell
export SHEET_SEQ_PROPS='                "props": {'
# shellcheck disable=SC2089  # the quotes are data for awk's ENVIRON and grep, never re-parsed by the shell
export SHEET_SEQ_PART='                  "part": "spaces"'
# shellcheck disable=SC2089  # the quotes are data for awk's ENVIRON and grep, never re-parsed by the shell
export SHEET_SEQ_REPL='                "mod": "my-sheet-side",'

# set_renderer spaces|sheet-side: point this run's generic patch variables at that renderer's
# anchors — the machinery below reads only the generic names, so the same patch, state and layout
# logic serves both renderers, differing only in the anchors.
set_renderer() {
  case "$1" in
    spaces)
      STOCK_MOD_NAME=spaces
      CLONE_MOD_NAME=my-spaces
      MOD_ANCHOR_IMPORT=$SPACES_ANCHOR_IMPORT
      MOD_ANCHOR_PLUS=$SPACES_ANCHOR_PLUS
      MOD_INSERT_IMPORT=$SPACES_INSERT_IMPORT
      MOD_REPLACEMENT_PLUS=$SPACES_REPLACEMENT_PLUS
      LAYOUT_KIND=line
      LAYOUT_FROM=$SPACES_LAYOUT_FROM
      LAYOUT_TO=$SPACES_LAYOUT_TO
      REFERENCE_CLONE_JS="$SCRIPT_DIR/reference/spaces.main.js" ;;
    sheet-side)
      STOCK_MOD_NAME=sheet-side
      CLONE_MOD_NAME=my-sheet-side
      MOD_ANCHOR_IMPORT=$SHEET_ANCHOR_IMPORT
      MOD_ANCHOR_PLUS=$SHEET_ANCHOR_PLUS
      MOD_INSERT_IMPORT=$SPACES_INSERT_IMPORT
      MOD_REPLACEMENT_PLUS=$SHEET_REPLACEMENT_PLUS
      LAYOUT_KIND=sequence
      LAYOUT_SEQ_MOD=$SHEET_SEQ_MOD
      LAYOUT_SEQ_PROPS=$SHEET_SEQ_PROPS
      LAYOUT_SEQ_PART=$SHEET_SEQ_PART
      LAYOUT_SEQ_REPL=$SHEET_SEQ_REPL
      REFERENCE_CLONE_JS="$SCRIPT_DIR/reference/sheet-side.main.js" ;;
    *) fail "internal error: unknown renderer $1" ;;
  esac
  STOCK_MOD_JS="$HERDR_HOME/mods/$STOCK_MOD_NAME/main.js"
  CLONE_DIR="$HERDR_HOME/mods/$CLONE_MOD_NAME"
  CLONE_JS="$CLONE_DIR/main.js"
  # shellcheck disable=SC2090  # consumed through awk's ENVIRON, so the quotes survive as data
  export MOD_ANCHOR_IMPORT MOD_ANCHOR_PLUS MOD_INSERT_IMPORT MOD_REPLACEMENT_PLUS
  export LAYOUT_KIND
  # shellcheck disable=SC2090  # consumed through awk's ENVIRON, so the quotes survive as data
  export LAYOUT_FROM LAYOUT_TO
  # shellcheck disable=SC2090  # consumed through awk's ENVIRON, so the quotes survive as data
  export LAYOUT_SEQ_MOD LAYOUT_SEQ_PROPS LAYOUT_SEQ_PART LAYOUT_SEQ_REPL
}

# reverse_layout_direction: turn the layout edit around (uninstall: the reference this plugin changed
# goes back to the stock renderer).
reverse_layout_direction() {
  local from mod
  if [ "$LAYOUT_KIND" = line ]; then
    from=$LAYOUT_FROM
    LAYOUT_FROM=$LAYOUT_TO LAYOUT_TO=$from
    # shellcheck disable=SC2090  # consumed through awk's ENVIRON, so the quotes survive as data
    export LAYOUT_FROM LAYOUT_TO
  else
    mod=$LAYOUT_SEQ_MOD
    LAYOUT_SEQ_MOD=$LAYOUT_SEQ_REPL LAYOUT_SEQ_REPL=$mod
    # shellcheck disable=SC2090  # consumed through awk's ENVIRON, so the quotes survive as data
    export LAYOUT_SEQ_MOD LAYOUT_SEQ_REPL
  fi
}
export NOTE_START='<!-- space-folder start -->'
export NOTE_END='<!-- space-folder end -->'

# Scratch space for Herdr output, patched files and backups: outside the Herdr home, which Herdr watches.
WORK_DIR=$(mktemp -d "${TMPDIR:-/tmp}/herdr-space-folder.XXXXXX") || fail "cannot create a temporary directory"
trap '[ "$KEEP_WORK_DIR" = 1 ] || rm -rf "$WORK_DIR"' EXIT
# An interrupt (Ctrl-C, SIGTERM, a closed terminal) rolls back like a failure: Herdr keeps the last working version.
trap 'fail "interrupted, rolling back"' INT TERM HUP

# The plugin folder must be whole: its files are what gets installed.
for f in $CLONE_HELPERS; do
  [ -f "$PLUGIN_HELPER_DIR/$f" ] || fail "the plugin's file mods/my-spaces/$f is missing: the plugin folder is incomplete, re-install it"
done
[ -f "$SCRIPT_DIR/reference/spaces.main.js" ] || fail "the plugin's file reference/spaces.main.js is missing: the plugin folder is incomplete, re-install it"
[ -f "$SCRIPT_DIR/reference/sheet-side.main.js" ] || fail "the plugin's file reference/sheet-side.main.js is missing: the plugin folder is incomplete, re-install it"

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
# when there is none. Also remembers the layout shown before this run (for a rollback). Runs once:
# the target-layout decision below may need it before the needs are known, and the work needs it
# after — ensure_pre_flight covers both.
PRE_FLIGHTED=0
pre_flight() {
  herdr_status
  [ "$HERDR_RC" -eq 0 ] || fail "cannot talk to Herdr (herdr-app status exited $HERDR_RC): $(oneline "$WORK_DIR/out") $(oneline "$WORK_DIR/err")"
  SHOWN_BEFORE=$(layout_in_status "$WORK_DIR/out")
  PRE_FLIGHTED=1
}
ensure_pre_flight() { [ "$PRE_FLIGHTED" = 1 ] || pre_flight; }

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
  SHOWN_CHANGED=1 SHOWN_TO=$CLONE_LAYOUT_NAME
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
# anchors) or for a string anywhere on a line (the spaces layout edit's).
require_line() { require_anchor count_whole_lines "$1" "$2"; }
require_text() { require_anchor count_lines_with "$1" "$2"; }

# count_sequence MOD PROPS PART FILE: the number of three-line whole-line sequences in FILE — its
# "mod", "props" and "part" lines in a row. The sheet-side spaces-part block is anchored as the
# sequence because the "mod" line alone appears once per part of the sheet sidebar.
count_sequence() {
  S1="$1" S2="$2" S3="$3" awk '
    {
      if (p2 == ENVIRON["S1"] && p1 == ENVIRON["S2"] && $0 == ENVIRON["S3"]) n++
      p2 = p1; p1 = $0
    }
    END { print n + 0 }' "$4" 2>/dev/null
}

# require_sequence MOD PROPS PART FILE: the sequence must appear on exactly one place of FILE, or the
# script refuses.
require_sequence() {
  local n
  [ -f "$4" ] || fail "$4 not found: it is the layout this script patches a clone of"
  n=$(count_sequence "$1" "$2" "$3" "$4")
  if [ "$n" -eq 0 ]; then
    fail "anchor not found in $4 (the sheet-side spaces part: the three-line mod/props/part sequence): Herdr's stock file changed, this script needs a new anchor. Nothing was patched"
  elif [ "$n" -ne 1 ]; then
    fail "anchor found $n times in $4 (the sheet-side spaces part: the three-line mod/props/part sequence): refusing to patch, the edit would not be unique. Nothing was patched"
  fi
}

# require_layout_anchors FILE: the layout the edit anchors on has the renderer's reference, once.
require_layout_anchors() {
  if [ "$LAYOUT_KIND" = line ]; then
    require_text "$LAYOUT_FROM" "$1"
  else
    require_sequence "$LAYOUT_SEQ_MOD" "$LAYOUT_SEQ_PROPS" "$LAYOUT_SEQ_PART" "$1"
  fi
}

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

# patch_layout SRC DST: DST is SRC with the standalone spaces block's "mod" pointed at the clone:
# every line containing LAYOUT_FROM gets it replaced by LAYOUT_TO.
patch_layout() {
  awk '{
    i = index($0, ENVIRON["LAYOUT_FROM"])
    if (i) $0 = substr($0, 1, i - 1) ENVIRON["LAYOUT_TO"] substr($0, i + length(ENVIRON["LAYOUT_FROM"]))
    print
  }' "$1" > "$2"
}

# patch_layout_sequence SRC DST: DST is SRC with the sheet-side spaces-part block's "mod" line pointed
# at the clone. The sequence is matched as a whole (the "mod" line alone is not unique — every part
# of the sheet sidebar has one), so lines are held back until the sequence is confirmed; a "mod" line
# that starts no sequence passes through unchanged.
patch_layout_sequence() {
  S1="$LAYOUT_SEQ_MOD" S2="$LAYOUT_SEQ_PROPS" S3="$LAYOUT_SEQ_PART" REPL="$LAYOUT_SEQ_REPL" awk '
    function flush() { if (held == 1) print hold[1]; else if (held == 2) { print hold[1]; print hold[2] }; held = 0 }
    {
      if (held == 2 && $0 == ENVIRON["S3"]) {
        print ENVIRON["REPL"]
        print hold[2]
        print $0
        held = 0
        next
      }
      if ((held == 0 && $0 == ENVIRON["S1"]) || (held == 1 && $0 == ENVIRON["S2"])) { hold[++held] = $0; next }
      flush()
      if ($0 == ENVIRON["S1"]) { hold[++held] = $0; next }
      print
    }
    END { flush() }' "$1" > "$2"
}

# compute_patched_layout SRC DST: the layout edit of SRC at DST, verified. The edit turns the sidebar
# block's reference to the renderer into the reference to the clone — or back: the direction is in
# LAYOUT_FROM/TO (the spaces line) or LAYOUT_SEQ_MOD/REPL (the sheet-side sequence); install points
# at the clone, uninstall back at the stock renderer.
compute_patched_layout() {
  local src="$1" dst="$2"
  require_layout_anchors "$src"
  if [ "$LAYOUT_KIND" = line ]; then
    patch_layout "$src" "$dst" || fail "could not compute the patched layout"
    [ "$(count_lines_with "$LAYOUT_FROM" "$dst")" -eq 0 ] || fail "internal error: $LAYOUT_FROM is still in the patched layout, nothing was written"
    [ "$(count_lines_with "$LAYOUT_TO" "$dst")" -eq 1 ] || fail "internal error: $LAYOUT_TO is not unique in the patched layout, nothing was written"
  else
    patch_layout_sequence "$src" "$dst" || fail "could not compute the patched layout"
    [ "$(count_sequence "$LAYOUT_SEQ_MOD" "$LAYOUT_SEQ_PROPS" "$LAYOUT_SEQ_PART" "$dst")" -eq 0 ] || fail "internal error: the stock sequence is still in the patched layout, nothing was written"
    [ "$(count_sequence "$LAYOUT_SEQ_REPL" "$LAYOUT_SEQ_PROPS" "$LAYOUT_SEQ_PART" "$dst")" -eq 1 ] || fail "internal error: the patched sequence is not unique in the patched layout, nothing was written"
  fi
}

# layout_renderer FILE: which sidebar renderer a layout references — "spaces", "sheet-side" or
# "neither" — by the reference this plugin would edit: a layout already pointing at one of the
# plugin's clones counts (that is this plugin's own edit, from an earlier install). A sheet-side
# reference whose spaces-part sequence is absent is "sheet-side" anyway: the anchor validation stops
# the run fail closed. A layout with no reference at all is the "neither" case — no sidebar patch.
layout_renderer() {
  local f="$1"
  if [ "$(count_lines_with "$SPACES_LAYOUT_TO" "$f")" -gt 0 ]; then echo spaces; return 0; fi
  if [ "$(count_sequence "$SHEET_SEQ_REPL" "$SHEET_SEQ_PROPS" "$SHEET_SEQ_PART" "$f")" -gt 0 ]; then echo sheet-side; return 0; fi
  if [ "$(count_lines_with "$SPACES_LAYOUT_FROM" "$f")" -gt 0 ]; then echo spaces; return 0; fi
  if [ "$(count_sequence "$SHEET_SEQ_MOD" "$SHEET_SEQ_PROPS" "$SHEET_SEQ_PART" "$f")" -gt 0 ]; then echo sheet-side; return 0; fi
  if [ "$(count_lines_with "$SHEET_REF" "$f")" -gt 0 ]; then echo sheet-side; return 0; fi
  echo neither
}

# --- The pieces of an install ------------------------------------------------------------------

# plugin_helper NAME: the plugin's file the clone uses as NAME (the flow and the decision module it
# imports as ./name.js).
plugin_helper() {
  case "$1" in
    space-folder.js) echo "$PLUGIN_FLOW" ;;
    logic.js) echo "$PLUGIN_LOGIC" ;;
    *) fail "internal error: unknown helper $1" ;;
  esac
}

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

# layout_patched: true when the sidebar block of my-layout points at the clone.
layout_patched() {
  [ -f "$CLONE_LAYOUT" ] || return 1
  if [ "$LAYOUT_KIND" = line ]; then
    [ "$(count_lines_with "$LAYOUT_TO" "$CLONE_LAYOUT")" -eq 1 ]
  else
    [ "$(count_sequence "$LAYOUT_SEQ_REPL" "$LAYOUT_SEQ_PROPS" "$LAYOUT_SEQ_PART" "$CLONE_LAYOUT")" -eq 1 ]
  fi
}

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

# write_note: append the marked block to the agent's notes once; never rewrite the file. The block is
# renderer-neutral (a home may hold either renderer's clone, or both after a layout change); the one
# machine-readable line records whether this plugin's install created my-layout, so a later uninstall
# can give the layout Herdr shows back (uninstall reverts only what this plugin changed).
LAYOUT_CREATED_FROM=""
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

- The spaces sidebar's renderer is installed as this plugin's clone — `mods/my-spaces` (of the stock
  `spaces` mod, the sidebar of the 0.1.18-style layouts) or `mods/my-sheet-side` (of the stock
  `sheet-side` mod, the sidebar the stock `main` layout uses since 0.1.20) — with two small edits in
  its `main.js`: an import of `./space-folder.js` and the new-space button's `run("space.new")`
  swapped for `newSpace()`. Everything else lives in the files the installer puts next to them:
  `space-folder.js` (the flow: a local focused space opens the OS folder picker `pickFolder`, confirm
  button "Create space"; the chosen folder goes to the stock `space.new` command with every other
  argument default, so the space's terminals start there, the Files panel shows it, it names itself
  after the repo or folder, and it is shown and focused at once; a cancelled picker creates nothing)
  and `logic.js` (the machine-guard and command-argument decisions, dependency-free, tested with
  node --test). The same two files serve both renderers. A focused space on a remote machine keeps
  today's behavior: the plain stock command, no dialog.
- `layouts/my-layout.json` has its spaces block pointed at the clone (the standalone block's
  `"mod": "my-spaces"`, or the sheet sidebar's spaces part's `"mod": "my-sheet-side"`). The layout is
  shared with files-drag and branch-switch, whose blocks this plugin leaves alone.
NOTE
    if [ -n "$LAYOUT_CREATED_FROM" ]; then
      printf '<!-- space-folder layout: created my-layout from %s -->\n' "$LAYOUT_CREATED_FROM"
    fi
    cat <<'NOTE' | with_script_dir
- Both clones belong to the user: Herdr never updates them. The clone was made by Herdr's own
  `mod.clone`, which the script re-runs after checking it is missing.
- Install (idempotent): `bash "@@SCRIPT_DIR@@/install.sh"`, or with the TUI plugin installed
  `herdr plugin action invoke space-folder.install`. The path is the script's own directory: the
  `space-folder` folder of a clone of `ablinovsibset-spec/herdr-plugins`, or the installed plugin
  directory; after a plugin update or reinstall it may change (`herdr plugin list`).
- Uninstall (returns the spaces block to the stock renderer, deletes `mods/my-spaces` and
  `mods/my-sheet-side` and this block; `my-layout` and the other plugins' blocks stay — and when this
  plugin's install created my-layout, the layout Herdr shows goes back to the layout it was cloned
  from):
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

# report_no_sidebar SOURCE_LAYOUT: the "neither renderer" case — the layout that would be patched
# references no spaces sidebar at all, so there is no new-space button to patch. Said clearly; the
# run still succeeds (a later version installs the cmd-n flow here as well).
report_no_sidebar() {
  local inspected
  if [ -n "$1" ]; then
    inspected="the layout Herdr shows ($1, $HERDR_HOME/layouts/$1.json)"
  else
    inspected="$CLONE_LAYOUT (the layout this plugin patches)"
  fi
  echo "the sidebar \"+\" was not patched: $inspected references neither sidebar renderer this"
  echo "plugin patches (the standalone spaces mod, or the sheet-side sidebar of the stock main"
  echo "layout), so there is no new-space button to take the folder question. The install finished"
  echo "without it."
  show_status
}

install_space_folder() {
  local need_js=0 need_helpers=0 need_layout=0 did_work=0 source_layout="" renderer

  # The layout to patch is my-layout, the clone the repo's plugins share (files-drag and
  # branch-switch may own it too). When it is missing, the layout Herdr shows decides whether there
  # is a sidebar to patch at all — and which renderer my-layout is cloned from: a stock shown layout
  # (Herdr 0.1.20's main, whose sidebar is sheet-side) is cloned first and the clone is what gets
  # patched; a layout already using the renderer (my-layout there, as files-drag leaves it) is
  # re-pointed in place.
  if [ -f "$CLONE_LAYOUT" ]; then
    renderer=$(layout_renderer "$CLONE_LAYOUT")
  else
    pre_flight
    source_layout=$SHOWN_BEFORE
    [ -f "$HERDR_HOME/layouts/$source_layout.json" ] \
      || fail "the layout Herdr shows ($source_layout) has no file in $HERDR_HOME/layouts: cannot clone it as $CLONE_LAYOUT_NAME"
    renderer=$(layout_renderer "$HERDR_HOME/layouts/$source_layout.json")
  fi
  if [ "$renderer" = neither ]; then
    report_no_sidebar "$source_layout"
    return 0
  fi
  set_renderer "$renderer"

  # What is in place, by the files this plugin owns (never by a folder's listing: Herdr adds files).
  if [ -d "$CLONE_DIR" ]; then
    [ -f "$CLONE_JS" ] || fail "$CLONE_JS is missing: mods/$CLONE_MOD_NAME is not a working clone. Remove the folder and re-run install"
    [ "$(clone_js_state "$CLONE_JS")" != other ] || fail "$CLONE_JS is neither the stock mod nor this plugin's edit: remove the mods/$CLONE_MOD_NAME folder and re-run install (nothing was written)"
  fi
  clone_js_needs_patch && need_js=1
  helpers_needed && need_helpers=1
  layout_patched || need_layout=1
  [ "$need_js$need_helpers$need_layout" = "000" ] || did_work=1

  if [ "$did_work" = 0 ]; then
    # Everything is in place: change nothing, switch nothing.
    echo "already installed: mods/$CLONE_MOD_NAME and layouts/$CLONE_LAYOUT_NAME.json are in place, nothing to do"
  else
    ensure_pre_flight
    # Validate the anchors before creating anything: on the stock renderer mod, and on the layout the
    # edit anchors on — the shown stock layout when my-layout is still to be cloned from it, else the
    # clone itself.
    if [ "$need_js" = 1 ]; then require_mod_anchors "$STOCK_MOD_JS"; fi
    if [ "$need_layout" = 1 ]; then
      if [ -n "$source_layout" ]; then
        require_layout_anchors "$HERDR_HOME/layouts/$source_layout.json"
      else
        require_layout_anchors "$CLONE_LAYOUT"
      fi
    fi

    if [ ! -d "$CLONE_DIR" ]; then
      CREATED_CLONE=1
      herdr_clone mod "$STOCK_MOD_NAME" "$CLONE_MOD_NAME"
    fi
    if [ -n "$source_layout" ]; then
      CREATED_LAYOUT=1
      LAYOUT_CREATED_FROM=$source_layout
      SHOWN_CHANGED=1 SHOWN_TO=$CLONE_LAYOUT_NAME # layout.clone shows the clone
      herdr_clone layout "$source_layout" "$CLONE_LAYOUT_NAME"
    fi
    [ -f "$CLONE_JS" ] || fail "Herdr did not create $CLONE_JS"
    [ -f "$CLONE_LAYOUT" ] || fail "Herdr did not create $CLONE_LAYOUT"

    # Compute every edit outside the Herdr home and validate it before anything is replaced.
    if [ "$need_js" = 1 ]; then
      compute_patched_clone "$CLONE_JS"
      [ "$CREATED_CLONE" = 1 ] || cp "$CLONE_JS" "$WORK_DIR/clone-main.js.bak" || fail "could not back up $CLONE_JS"
    fi
    if [ "$need_helpers" = 1 ]; then stage_helpers; fi
    if [ "$need_layout" = 1 ]; then
      compute_patched_layout "$CLONE_LAYOUT" "$WORK_DIR/my-layout.json"
      [ "$CREATED_LAYOUT" = 1 ] || cp "$CLONE_LAYOUT" "$WORK_DIR/my-layout.json.bak" || fail "could not back up $CLONE_LAYOUT"
    fi

    # Write atomically. The clone's helpers go in before its main.js, which imports them: a load whose
    # relative import is missing fails (Herdr keeps the previous version and lists the error).
    write_helpers
    if [ "$need_js" = 1 ]; then
      PATCHED_CLONE=1
      replace_file "$WORK_DIR/clone-main.js" "$CLONE_JS" || fail "could not write $CLONE_JS"
    fi
    if [ "$need_layout" = 1 ]; then
      PATCHED_LAYOUT=1
      replace_file "$WORK_DIR/my-layout.json" "$CLONE_LAYOUT" || fail "could not write $CLONE_LAYOUT"
    fi
    echo "installed: the sidebar \"+\" asks for a folder for the new space (layout $CLONE_LAYOUT_NAME)"
  fi

  # Herdr's own word on the result, in both paths: the mod checked (exit code only), then the status,
  # then a note when the layout clone is older than the running Herdr.
  check_mod "$CLONE_DIR"
  show_status
  version_check
  # This run did some work: the user must end on the clone, even when only the mod was repaired.
  if [ "$did_work" = 1 ]; then ensure_layout_shown; fi
  finish_run
}

# --- uninstall ---------------------------------------------------------------------------------
# Return what install changed, nothing else: the sidebar block of my-layout goes back to the stock
# renderer (only while it points at a clone of this plugin), the mod folders and the agent note go.
# my-layout and my-files may belong to files-drag: never deleted, never re-created. The shown layout
# goes back to the layout this plugin cloned my-layout from — but only when the note's marker says
# this plugin's install created my-layout, the app still shows it, and its reference was still this
# plugin's to revert; any other layout the app shows is left alone.

# layout_references_our_clone FILE: true when the layout's sidebar block points at this renderer's
# clone — the reference this plugin's install would have written (spaces: the standalone block's
# "mod" line; sheet-side: the spaces part's).
layout_references_our_clone() {
  if [ "$LAYOUT_KIND" = line ]; then
    [ "$(count_lines_with "$LAYOUT_TO" "$1")" -gt 0 ]
  else
    [ "$(count_lines_with "$LAYOUT_SEQ_REPL" "$1")" -gt 0 ]
  fi
}

# layout_created_from: the layout name this plugin's install created my-layout from, as its note
# records it — "" when the note doesn't say so (my-layout existed before the install, or the note is
# from an older version of the plugin).
layout_created_from() {
  local line src
  [ -f "$NOTES_FILE" ] || return 0
  line=$(grep -F '<!-- space-folder layout: created my-layout from ' "$NOTES_FILE" | head -n 1)
  [ -n "$line" ] || return 0
  src=${line##*created my-layout from }
  src=${src%% -->*}
  printf '%s\n' "$src"
}

uninstall_space_folder() {
  local did_work=0 done="" r revert_renderers="" remove_clones="" created_from=""

  # What is present, per renderer: the reference in my-layout (only while it points at this plugin's
  # clone), the clone folders (either, or both after the layout changed between installs), the note.
  for r in spaces sheet-side; do
    set_renderer "$r"
    if [ -f "$CLONE_LAYOUT" ] && layout_references_our_clone "$CLONE_LAYOUT"; then
      revert_renderers="$revert_renderers $r"
    fi
    [ -e "$CLONE_DIR" ] && remove_clones="$remove_clones $CLONE_MOD_NAME"
  done
  local need_note=0
  if [ -f "$NOTES_FILE" ] && grep -qF "$NOTE_START" "$NOTES_FILE"; then need_note=1; fi
  [ -z "$revert_renderers$remove_clones" ] && [ "$need_note" = 0 ] || did_work=1

  pre_flight
  if [ "$did_work" = 0 ]; then
    echo "nothing to uninstall: neither mods/my-spaces, mods/my-sheet-side, their sidebar blocks nor the note is in $HERDR_HOME"
  else
    # Compute every edit outside the Herdr home and validate it before anything is replaced. The
    # reverts chain through one work file, so my-layout is written once, from one backup.
    if [ -n "$revert_renderers" ]; then
      local src="$CLONE_LAYOUT" step=0
      for r in $revert_renderers; do
        set_renderer "$r"
        reverse_layout_direction
        step=$((step + 1))
        compute_patched_layout "$src" "$WORK_DIR/my-layout.$step"
        src="$WORK_DIR/my-layout.$step"
      done
      cp "$WORK_DIR/my-layout.$step" "$WORK_DIR/my-layout.json" || fail "could not stage the reverted layout"
      cp "$CLONE_LAYOUT" "$WORK_DIR/my-layout.json.bak" || fail "could not back up $CLONE_LAYOUT"
      # Read while the note is still in place: the marker for the shown-layout revert below.
      created_from=$(layout_created_from)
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

    # Write. The layout first (it points at the folders), then the shown layout this plugin switched
    # (nothing on screen may refer to a folder about to disappear), then the folders set aside until
    # the run is over, then the note.
    if [ -n "$revert_renderers" ]; then
      REMOVED_LAYOUT_REF=1
      replace_file "$WORK_DIR/my-layout.json" "$CLONE_LAYOUT" || fail "could not write $CLONE_LAYOUT"
      done="$done the spaces block of layouts/$CLONE_LAYOUT_NAME.json points at the stock renderer again,"
    fi
    if [ -n "$created_from" ] && [ "$SHOWN_BEFORE" = "$CLONE_LAYOUT_NAME" ] && [ -f "$HERDR_HOME/layouts/$created_from.json" ]; then
      SHOWN_CHANGED=1 SHOWN_TO=$created_from
      herdr_do layout.switch "{\"name\":\"$created_from\"}"
      [ "$HERDR_RC" -eq 0 ] || fail "Herdr could not show layout $created_from again (herdr-app do layout.switch exited $HERDR_RC): $(oneline "$WORK_DIR/out") $(oneline "$WORK_DIR/err")"
      done="$done layout $created_from is shown again,"
    fi
    if [ -n "$remove_clones" ]; then
      for r in $remove_clones; do
        CLONE_ASIDES="$CLONE_ASIDES $r"
        mv "$HERDR_HOME/mods/$r" "$HERDR_HOME/mods/.$r.$$.old" \
          || { CLONE_ASIDES="${CLONE_ASIDES% $r}"; fail "could not remove $HERDR_HOME/mods/$r"; }
        done="$done mods/$r is removed,"
      done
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
