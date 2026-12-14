#!/usr/bin/env bash
# branch-switch (a plugin of ablinovsibset-spec/herdr-plugins): click the branch name in a pane
# header of Herdr desktop to switch branches from a popup list; also by the hotkey cmd-shift-g and
# the palette.
#
# Usage: install.sh [install|refresh|uninstall]
#   install    (default) clone the stock sheet-pane mod and main layout through Herdr, patch the
#              pane-header clone, put the plugin's branches mod next to it, bind the hotkey when it
#              is free, show the cloned layout (idempotent); retire the status-bar clone of the
#              plugin's earlier versions, if one is left
#   refresh    re-create the pane-header clone from the current stock mod and re-apply the patch;
#              replace the branches mod with this plugin's copy
#   uninstall  return the pane headers of my-layout to the stock mod, remove the hotkey and both mod
#              folders
#   --help     show this help
# Works with HERDR_APP_HOME when set, otherwise ~/.config/herdr-app. Bash 3.2 + BSD awk/grep/sed only.

set -u

# --- Rollback state ----------------------------------------------------------------------------
# What this run has changed in the Herdr home so far. Set right BEFORE each change, so a failure in
# the middle of a change still restores a sane state. Herdr keeps working on the last working version.
CREATED_CLONE=0      # this run cloned mods/my-sheet-pane
CREATED_LAYOUT=0     # this run cloned layouts/my-layout.json
STASHED_CLONE=""     # refresh: where the previous pane-header clone was moved to
PATCHED_CLONE=0      # this run replaced the clone's main.js (backup: $WORK_DIR/clone-main.js.bak)
HELPERS_BEFORE=""    # this run wrote the clone's helper files: "name=present|absent ..." for each
PATCHED_LAYOUT=0     # this run replaced layouts/my-layout.json (backup: $WORK_DIR/my-layout.json.bak)
BRANCHES_ASIDE=""    # a previous mods/branches this run moved aside (to be deleted once the run succeeds)
CREATED_BRANCHES=0   # this run put mods/branches where there was none
PATCHED_KEYS=0       # this run replaced keys.json (backup: $WORK_DIR/keys.json.bak)
NOTE_CHANGED=0       # this run appended the note to AGENTS.local.md, or uninstall removed the block
NOTE_BACKUP=""       # the notes file as it was before that ("" while NOTE_CHANGED is 1: it did not exist)
REMOVED_LAYOUT_REF=0 # uninstall: this run returned the header block to sheet-pane (backup as above)
REMOVED_KEYS=0       # uninstall: this run removed the binding from keys.json (backup as above)
CLONE_ASIDE=""       # uninstall: where mods/my-sheet-pane was moved to
LEGACY_ASIDE=""      # where mods/my-workspace-status (the status-bar clone of versions before the
                     # pane header) was moved to: under mods-old/ to keep (install, refresh), or a
                     # hidden name in mods/ to delete (uninstall)
LEGACY_LAYOUTS=""    # the layouts this run returned from my-workspace-status to workspace-status:
                     # "name ..." (each backup: $WORK_DIR/legacy-<name>.json.bak)
TEMP_FILE=""         # a hidden temporary file in the Herdr home on its way onto a target (replace_file)
TEMP_DIR=""          # a hidden temporary folder in mods/ on its way onto mods/branches
KEEP_WORK_DIR=0      # a rollback could not restore a backup: keep $WORK_DIR (and the backup) for the person
SHOWN_BEFORE=""      # the layout Herdr showed before this run
SHOWN_CHANGED=0      # this run switched the shown layout (layout.clone switches too)
KEYS_ERROR_BEFORE=absent # keys.json.error before the hotkey was written: absent, or its checksum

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
  [ "$((CREATED_CLONE + CREATED_LAYOUT + PATCHED_CLONE + PATCHED_LAYOUT + CREATED_BRANCHES + \
      SHOWN_CHANGED + PATCHED_KEYS + REMOVED_LAYOUT_REF + REMOVED_KEYS + NOTE_CHANGED))" -ne 0 ]
}

# rollback: best-effort restore of everything this run changed; never fails itself. The shown layout
# goes back first, so nothing on screen refers to a mod that is about to disappear.
rollback() {
  local item name state
  if ! any_change \
     && [ -z "$STASHED_CLONE$BRANCHES_ASIDE$CLONE_ASIDE$LEGACY_ASIDE$LEGACY_LAYOUTS$TEMP_FILE$TEMP_DIR$HELPERS_BEFORE" ]; then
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
  if [ "$REMOVED_KEYS$PATCHED_KEYS" != "00" ]; then
    restore_file "$WORK_DIR/keys.json.bak" "$KEYS_FILE"
  fi
  if [ -n "$LEGACY_ASIDE" ]; then
    rm -rf "$LEGACY_DIR"
    mv "$LEGACY_ASIDE" "$LEGACY_DIR" || echo "rollback: the status-bar clone is kept at $LEGACY_ASIDE; move it back to $LEGACY_DIR" >&2
  fi
  if [ -n "$CLONE_ASIDE" ]; then
    rm -rf "$CLONE_DIR"
    mv "$CLONE_ASIDE" "$CLONE_DIR" || echo "rollback: the pane-header clone is kept at $CLONE_ASIDE; move it back to $CLONE_DIR" >&2
  elif [ -n "$STASHED_CLONE" ]; then
    rm -rf "$CLONE_DIR"
    mv "$STASHED_CLONE" "$CLONE_DIR" || echo "rollback: the previous pane-header clone is kept at $STASHED_CLONE; move it back to $CLONE_DIR" >&2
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
  [ -z "$TEMP_DIR" ] || rm -rf "$TEMP_DIR"
  if [ "$CREATED_BRANCHES" = 1 ]; then
    rm -rf "$BRANCHES_DIR"
  elif [ -n "$BRANCHES_ASIDE" ]; then
    rm -rf "$BRANCHES_DIR"
    mv "$BRANCHES_ASIDE" "$BRANCHES_DIR" || echo "rollback: the previous branches mod is kept at $BRANCHES_ASIDE; move it back to $BRANCHES_DIR" >&2
  fi
  if [ "$CREATED_LAYOUT" = 1 ]; then
    rm -f "$CLONE_LAYOUT"
  elif [ "$PATCHED_LAYOUT$REMOVED_LAYOUT_REF" != "00" ]; then
    restore_file "$WORK_DIR/my-layout.json.bak" "$CLONE_LAYOUT"
  fi
  # Last, as they went first: a layout this run edited afterwards was backed up without its
  # status-bar block, so that backup must not be the last word on the file.
  for name in $LEGACY_LAYOUTS; do
    restore_file "$WORK_DIR/legacy-$name.json.bak" "$HERDR_HOME/layouts/$name.json"
  done
  [ -z "$TEMP_FILE" ] || rm -f "$TEMP_FILE"
  return 0
}

# forget_changes: the mode worked and was verified by Herdr; from here on a failure must not undo it
# (e.g. a note that cannot be written). What was set aside for a rollback is deleted for real now,
# except the status-bar clone that install and refresh retire: it is kept under mods-old/.
forget_changes() {
  rm -rf "$BRANCHES_ASIDE" "$CLONE_ASIDE" 2>/dev/null
  CREATED_CLONE=0 CREATED_LAYOUT=0 STASHED_CLONE="" PATCHED_CLONE=0 HELPERS_BEFORE="" PATCHED_LAYOUT=0
  BRANCHES_ASIDE="" CREATED_BRANCHES=0 PATCHED_KEYS=0 REMOVED_LAYOUT_REF=0 REMOVED_KEYS=0 CLONE_ASIDE=""
  # The retired status-bar clone stays under mods-old/ (install, refresh); elsewhere it is deleted.
  case "$LEGACY_ASIDE" in "$OLD_MODS_DIR"/*) ;; *) rm -rf "$LEGACY_ASIDE" 2>/dev/null ;; esac
  LEGACY_ASIDE="" LEGACY_LAYOUTS=""
  TEMP_FILE="" TEMP_DIR="" SHOWN_CHANGED=0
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

  install    (default) Clone the stock Herdr sheet-pane mod and main layout through Herdr and patch
             the pane-header clone so the branch name opens the branches popup; put the plugin's
             branches mod next to it; bind cmd-shift-g when the chord is free; show the cloned layout.
             The status-bar clone of the plugin's earlier versions, if left, is retired. Re-running
             it changes nothing when everything is already in place.
  refresh    After a Herdr or plugin update: re-create the pane-header clone from the current stock mod
             and re-apply the patch (the previous clone is kept under mods-old/); replace the branches
             mod with this plugin's copy. The layout clone is left alone.
  uninstall  Return the pane-header block of my-layout to the stock sheet-pane mod, remove cmd-shift-g
             when it opens branches, delete mods/my-sheet-pane and mods/branches and the agent
             note. my-layout itself and my-files (files-drag) are left alone.

Home: $HERDR_APP_HOME or ~/.config/herdr-app
Needs Herdr desktop 0.1.20 or newer (the pane header mod sheet-pane).
Full rollback without uninstall: herdr-app do layout.switch '{"name":"main"}' (or ctrl-alt-shift-escape)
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

STOCK_MOD_NAME=sheet-pane
MIN_HERDR=0.1.20 # the first Herdr desktop whose stock main layout has the pane header mod sheet-pane
REFERENCE_HERDR=0.1.21 # the Herdr whose stock sheet-pane main.js the reference clone was made from
STOCK_MOD_JS="$HERDR_HOME/mods/$STOCK_MOD_NAME/main.js"
STOCK_LAYOUT="$HERDR_HOME/layouts/main.json"
CLONE_MOD_NAME=my-sheet-pane
CLONE_DIR="$HERDR_HOME/mods/$CLONE_MOD_NAME"
CLONE_JS="$CLONE_DIR/main.js"
BRANCHES_NAME=branches
BRANCHES_DIR="$HERDR_HOME/mods/$BRANCHES_NAME"
CLONE_LAYOUT_NAME=my-layout
CLONE_LAYOUT="$HERDR_HOME/layouts/$CLONE_LAYOUT_NAME.json"
KEYS_FILE="$HERDR_HOME/keys.json"
KEYS_ERROR_FILE="$HERDR_HOME/keys.json.error"
NOTES_FILE="$HERDR_HOME/AGENTS.local.md"
OLD_MODS_DIR="$HERDR_HOME/mods-old"

# What the plugin installed before the pane header (Herdr desktop < 0.1.19 had a status row): a clone
# of the stock workspace-status mod and a layout block pointing at it. Every mode retires what is left
# of it, so Herdr stops loading a dead mod with its timer.
LEGACY_MOD_NAME=my-workspace-status
LEGACY_DIR="$HERDR_HOME/mods/$LEGACY_MOD_NAME"
# shellcheck disable=SC2089  # the quotes are data for awk's ENVIRON, never re-parsed by the shell
export LEGACY_LAYOUT_FROM='"mod": "my-workspace-status"'
# shellcheck disable=SC2089  # the quotes are data for awk's ENVIRON, never re-parsed by the shell
export LEGACY_LAYOUT_TO='"mod": "workspace-status"'

# The plugin's own files: the branches mod (copied whole, the fetch button's icon with it) and the
# files the pane-header clone uses (the helpers it imports as ./name.js).
PLUGIN_BRANCHES_DIR="$SCRIPT_DIR/mods/branches"
PLUGIN_HEADER="$SCRIPT_DIR/mods/my-sheet-pane"
PLUGIN_LOGIC="$PLUGIN_BRANCHES_DIR/logic.js"
PLUGIN_REPO="$PLUGIN_BRANCHES_DIR/repo.js"
BRANCHES_FILES="mod.json main.js logic.js repo.js branch-sync.svg"
CLONE_HELPERS="pane-branch.js readers.js logic.js repo.js"
REFERENCE_CLONE_JS="$SCRIPT_DIR/reference/my-sheet-pane.main.js"

# plugin_helper NAME: the plugin's file the clone uses as NAME (the .js helpers it imports as ./name.js).
plugin_helper() {
  case "$1" in
    logic.js) echo "$PLUGIN_LOGIC" ;;
    repo.js) echo "$PLUGIN_REPO" ;;
    pane-branch.js | readers.js) echo "$PLUGIN_HEADER/$1" ;;
    *) fail "internal error: unknown helper $1" ;;
  esac
}

# The pane-header edit: four whole-line anchors of the stock sheet-pane/main.js (l.3, l.38, l.53, l.84
# on 0.1.21), each occurring exactly once. The clone gains an import, an init/close pair that creates
# the helper once, a context for render (the stock header never needed one), and the stock
# `folder · branch` line swapped for the helper's element. Everything new lives in pane-branch.js;
# matched with grep -xFc and applied with $0 == in awk, so no escaping.
export MOD_ANCHOR_IMPORT='import { panes, props, run, theme, home } from "herdr";'
export MOD_ANCHOR_INIT='  init() { this.hovered = false; }'
export MOD_ANCHOR_RENDER='  render() {'
export MOD_ANCHOR_WHERE='      .child(div().flex_1().truncate().text_color(t.dim).child(p.branch ? `${folder(p.cwd)} · ${p.branch}` : folder(p.cwd)))'
export MOD_INSERT_IMPORT='import { PaneBranch } from "./pane-branch.js";'
export MOD_INSERT_INIT='  init(_props, cx) {
    this.hovered = false;
    this.branch = new PaneBranch(cx);
  }

  close(cx) {
    this.branch?.stop();
  }

'
export MOD_CREATE_LINE='    this.branch = new PaneBranch(cx);'
export MOD_STOP_LINE='    this.branch?.stop();'
export MOD_REPLACEMENT_RENDER='  render(cx) {'
export MOD_REPLACEMENT_WHERE='      .child(this.branch.where(p, t, cx))'
# The pane header of the stock main layout (and of a clone of it) is the one "mod" line of
# content.pane.header; it only points at the mod clone. Herdr re-serialises cloned layouts, so never
# anchor on more than this line.
# shellcheck disable=SC2089  # the quotes are data for awk's ENVIRON, never re-parsed by the shell
export LAYOUT_ANCHOR='"mod": "sheet-pane"'
# shellcheck disable=SC2089  # the quotes are data for awk's ENVIRON, never re-parsed by the shell
export LAYOUT_REPLACEMENT='"mod": "my-sheet-pane"'
# The direction of the layout edit: install points the block at the clone, uninstall back at the stock mod.
LAYOUT_FROM="$LAYOUT_ANCHOR" LAYOUT_TO="$LAYOUT_REPLACEMENT"
# shellcheck disable=SC2090  # consumed through awk's ENVIRON, so the quotes survive as data
export LAYOUT_FROM LAYOUT_TO
# The hotkey, in the string form keys.json uses for mod.open (like "cmd-p": "mod.open:picker").
KEYS_ACTION_NAME=mod.open:branches
export KEYS_KEY='"cmd-shift-g"'
export KEYS_ENTRY="\"cmd-shift-g\": \"$KEYS_ACTION_NAME\""
export NOTE_START='<!-- branch-switch start -->'
export NOTE_END='<!-- branch-switch end -->'

# Scratch space for Herdr output, patched files and backups: outside the Herdr home, which Herdr watches.
WORK_DIR=$(mktemp -d "${TMPDIR:-/tmp}/herdr-branch-switch.XXXXXX") || fail "cannot create a temporary directory"
trap '[ "$KEEP_WORK_DIR" = 1 ] || rm -rf "$WORK_DIR"' EXIT
# An interrupt (Ctrl-C, SIGTERM, a closed terminal) rolls back like a failure: Herdr keeps the last working version.
trap 'fail "interrupted, rolling back"' INT TERM HUP

# The plugin folder must be whole: its files are what gets installed.
for f in $BRANCHES_FILES; do
  [ -f "$PLUGIN_BRANCHES_DIR/$f" ] || fail "the plugin's file mods/$BRANCHES_NAME/$f is missing: the plugin folder is incomplete, re-install it"
done
for f in $CLONE_HELPERS; do
  [ -f "$(plugin_helper "$f")" ] || fail "the plugin's file $(plugin_helper "$f" | sed "s|^$SCRIPT_DIR/||") is missing: the plugin folder is incomplete, re-install it"
done
[ -f "$REFERENCE_CLONE_JS" ] || fail "the plugin's file reference/$CLONE_MOD_NAME.main.js is missing: the plugin folder is incomplete, re-install it"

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
  [ "$HERDR_RC" -eq 0 ] || fail "Herdr's check of $1 failed (herdr-app check exited $HERDR_RC): $(oneline "$WORK_DIR/out") $(oneline "$WORK_DIR/err"). To rebuild both mods from the current stock mod and this plugin: bash \"$SCRIPT_DIR/install.sh\" refresh"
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
      (install clones main as my-layout again, re-applies the pane-header edit and shows it;
        the edits of files-drag and space-folder, if they are installed, need their own install
        afterwards. Or, by hand:
        herdr-app do layout.clone '{"name":"main","as":"my-layout"}' once the old clone is gone, then re-run install.)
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

# require_anchor COUNT TEXT FILE [REASON]: COUNT (count_lines_with or count_whole_lines) must find
# TEXT on exactly one line of FILE, or the script refuses. REASON (a sentence or more) replaces the
# default one for a file that is not the stock's: a layout clone's.
require_anchor() {
  local n
  [ -f "$3" ] || fail "$3 not found: it is the stock file this script patches a clone of. Herdr desktop $MIN_HERDR or newer is needed. Nothing was patched"
  n=$("$1" "$2" "$3")
  if [ "$n" -eq 0 ]; then
    fail "anchor not found in $3 ($2): ${4:-Herdr changed its stock file: this script needs a new anchor. Nothing was patched}"
  elif [ "$n" -ne 1 ]; then
    fail "anchor found $n times in $3 ($2): refusing to patch, the edit would not be unique. Nothing was patched"
  fi
}

# require_line LINE FILE / require_text TEXT FILE: the same for a whole line (the pane-header edit's
# anchors) or for a string anywhere on a line (the layout edit's).
require_line() { require_anchor count_whole_lines "$1" "$2"; }
require_text() { require_anchor count_lines_with "$1" "$2"; }

# require_mod_anchors FILE: the stock pane-header mod (or a clone of it) has all four anchors, once each.
require_mod_anchors() {
  require_line "$MOD_ANCHOR_IMPORT" "$1"
  require_line "$MOD_ANCHOR_INIT" "$1"
  require_line "$MOD_ANCHOR_RENDER" "$1"
  require_line "$MOD_ANCHOR_WHERE" "$1"
}

# clone_js_state FILE: stock, patched or other, by whole lines of a pane-header clone's main.js.
clone_js_state() {
  local f="$1"
  if [ "$(count_whole_lines "$MOD_INSERT_IMPORT" "$f")" -eq 1 ] && [ "$(count_whole_lines "$MOD_CREATE_LINE" "$f")" -eq 1 ] \
     && [ "$(count_whole_lines "$MOD_STOP_LINE" "$f")" -eq 1 ] && [ "$(count_whole_lines "$MOD_REPLACEMENT_WHERE" "$f")" -eq 1 ] \
     && [ "$(count_whole_lines "$MOD_REPLACEMENT_RENDER" "$f")" -eq 1 ] && [ "$(count_whole_lines "$MOD_ANCHOR_INIT" "$f")" -eq 0 ]; then
    echo patched
  elif [ "$(count_whole_lines "$MOD_ANCHOR_IMPORT" "$f")" -eq 1 ] && [ "$(count_whole_lines "$MOD_ANCHOR_INIT" "$f")" -eq 1 ] \
       && [ "$(count_whole_lines "$MOD_ANCHOR_RENDER" "$f")" -eq 1 ] && [ "$(count_whole_lines "$MOD_ANCHOR_WHERE" "$f")" -eq 1 ] \
       && [ "$(count_whole_lines "$MOD_INSERT_IMPORT" "$f")" -eq 0 ] && [ "$(count_whole_lines "$MOD_CREATE_LINE" "$f")" -eq 0 ] \
       && [ "$(count_whole_lines "$MOD_STOP_LINE" "$f")" -eq 0 ] && [ "$(count_whole_lines "$MOD_REPLACEMENT_WHERE" "$f")" -eq 0 ]; then
    echo stock
  else
    echo other
  fi
}

# patch_mod SRC DST: DST is the stock pane-header mod with the four edits: the import after the stock
# herdr import, init/close for the helper instead of the stock one-line init, a context for render,
# and the `folder · branch` line swapped for the helper's element.
# The strings go in through ENVIRON (not -v), so they are taken literally.
patch_mod() {
  awk '
    $0 == ENVIRON["MOD_ANCHOR_INIT"]   { printf "%s", ENVIRON["MOD_INSERT_INIT"]; next }
    $0 == ENVIRON["MOD_ANCHOR_WHERE"]  { print ENVIRON["MOD_REPLACEMENT_WHERE"]; next }
    $0 == ENVIRON["MOD_ANCHOR_RENDER"] { print ENVIRON["MOD_REPLACEMENT_RENDER"]; next }
    { print }
    $0 == ENVIRON["MOD_ANCHOR_IMPORT"] { print ENVIRON["MOD_INSERT_IMPORT"] }
  ' "$1" > "$2"
}

# compute_patched_clone SRC: the edit of SRC (a stock pane-header main.js) in $WORK_DIR/clone-main.js,
# verified. On Herdr 0.1.21 the result is known byte for byte; a later stock mod gets the same edits.
compute_patched_clone() {
  require_mod_anchors "$1"
  patch_mod "$1" "$WORK_DIR/clone-main.js" || fail "could not compute the patched pane-header clone"
  [ "$(count_whole_lines "$MOD_ANCHOR_INIT" "$WORK_DIR/clone-main.js")" -eq 0 ] || fail "internal error: the stock init is still in the patched clone, nothing was written"
  [ "$(count_whole_lines "$MOD_ANCHOR_WHERE" "$WORK_DIR/clone-main.js")" -eq 0 ] || fail "internal error: the stock folder-and-branch line is still in the patched clone, nothing was written"
  [ "$(count_whole_lines "$MOD_ANCHOR_RENDER" "$WORK_DIR/clone-main.js")" -eq 0 ] || fail "internal error: the stock render line is still in the patched clone, nothing was written"
  [ "$(count_whole_lines "$MOD_INSERT_IMPORT" "$WORK_DIR/clone-main.js")" -eq 1 ] || fail "internal error: the helper import is not unique in the patched clone, nothing was written"
  [ "$(count_whole_lines "$MOD_CREATE_LINE" "$WORK_DIR/clone-main.js")" -eq 1 ] || fail "internal error: the helper's init line is not unique in the patched clone, nothing was written"
  [ "$(count_whole_lines "$MOD_STOP_LINE" "$WORK_DIR/clone-main.js")" -eq 1 ] || fail "internal error: the helper's close line is not unique in the patched clone, nothing was written"
  [ "$(count_whole_lines "$MOD_REPLACEMENT_RENDER" "$WORK_DIR/clone-main.js")" -eq 1 ] || fail "internal error: render's context is not unique in the patched clone, nothing was written"
  [ "$(count_whole_lines "$MOD_REPLACEMENT_WHERE" "$WORK_DIR/clone-main.js")" -eq 1 ] || fail "internal error: the helper's element is not unique in the patched clone, nothing was written"
  [ "$(count_whole_lines "$MOD_ANCHOR_IMPORT" "$WORK_DIR/clone-main.js")" -eq 1 ] || fail "internal error: the stock herdr import is not unique in the patched clone, nothing was written"
  if ! cmp -s "$WORK_DIR/clone-main.js" "$REFERENCE_CLONE_JS"; then
    echo "note: the stock $STOCK_MOD_NAME mod is not Herdr $REFERENCE_HERDR's; the edit was applied to the current one"
  fi
}

# patch_layout SRC DST: DST is SRC with every line's LAYOUT_FROM replaced by LAYOUT_TO: the pane
# header's "mod" pointed at the clone (install), back at the stock mod (uninstall), or a layout's
# status block back at workspace-status (what an earlier version of this plugin left).
patch_layout() {
  awk '{
    i = index($0, ENVIRON["LAYOUT_FROM"])
    if (i) $0 = substr($0, 1, i - 1) ENVIRON["LAYOUT_TO"] substr($0, i + length(ENVIRON["LAYOUT_FROM"]))
    print
  }' "$1" > "$2"
}

# compute_patched_layout SRC: the layout edit of SRC in $WORK_DIR/my-layout.json, verified.
compute_patched_layout() {
  require_text "$LAYOUT_FROM" "$1" "$(layout_clone_reason "$1")"
  patch_layout "$1" "$WORK_DIR/my-layout.json" || fail "could not compute the patched layout"
  [ "$(count_lines_with "$LAYOUT_FROM" "$WORK_DIR/my-layout.json")" -eq 0 ] || fail "internal error: $LAYOUT_FROM is still in the patched layout, nothing was written"
  [ "$(count_lines_with "$LAYOUT_TO" "$WORK_DIR/my-layout.json")" -eq 1 ] || fail "internal error: $LAYOUT_TO is not unique in the patched layout, nothing was written"
}

# layout_clone_reason FILE: why a layout clone cannot be patched (it was cloned from an older
# Herdr's layout, which has no pane header mod to point at the clone) and how to re-clone it. Manual
# edits of my-layout are not kept; copy them over afterwards.
layout_clone_reason() {
  cat <<EOF
it was cloned from an older Herdr's layout, which has no pane header mod ($STOCK_MOD_NAME) to point at the clone. To re-clone it:
  herdr-app do layout.switch '{"name":"main"}'
  mv "$1" "$1.old-\$(date +%Y%m%d-%H%M%S)"
  bash "$SCRIPT_DIR/install.sh" install
(an install clones main as my-layout again, re-applies the pane-header edit and shows it; the edits of files-drag and space-folder, if they are installed, need their own install afterwards. Or, by hand:
  herdr-app do layout.clone '{"name":"main","as":"my-layout"}' once the old clone is gone, then re-run install). Nothing was written
EOF
}

# --- keys.json ---------------------------------------------------------------------------------
# keys.json is pretty-printed JSON with sections ("global", "terminal", ...), one binding per line,
# written by Herdr without a final newline. Every edit is line-based, computed in $WORK_DIR first, and
# reproduces the file byte for byte apart from the lines it changes.

# count_chars FILE CHAR: how many times CHAR occurs in FILE.
count_chars() { tr -dc "$2" < "$1" 2>/dev/null | wc -c | tr -d ' '; }

# line_count FILE: the number of lines of FILE (its newlines; a last line without one still counts
# as a line for awk, which is why the keys edits compare newline counts on both sides).
line_count() { wc -l < "$1" | tr -d ' '; }

# keys_key_action FILE: the action "cmd-shift-g" is bound to in FILE, when the chord is bound anywhere
# (every section counts: a terminal binding shadows the global one); nothing when it is free. The string
# form of an action comes out as written ("terminal.copy"); the object form as its text.
keys_key_action() {
  grep -E "^[[:space:]]*\"cmd-shift-g\"[[:space:]]*:" "$1" 2>/dev/null | head -n 1 \
    | sed -E 's/^[^:]*:[[:space:]]*//; s/,[[:space:]]*$//; s/^"(.*)"$/\1/'
}

# keys_bound_to_branches FILE: true when some line's value is the string "mod.open:branches" (the key
# may differ: a person may have bound another chord).
keys_bound_to_branches() {
  grep -qE "^[[:space:]]*\"[^\"]*\"[[:space:]]*:[[:space:]]*\"mod\.open:branches\"[[:space:]]*,?[[:space:]]*$" "$1" 2>/dev/null
}

# keys_global_open FILE: the "global" section's opening line as "<line> multi" (the entries follow on
# their own lines, possibly none) or "<line> empty" ("global": {} on one line); nothing when the file
# has no such line, or more than one, or one with entries on the same line (then the hotkey is skipped).
keys_global_open() {
  local found
  found=$(awk '
    /^[ \t]*"global":[ \t]*\{[ \t]*$/             { print NR " multi"; next }
    /^[ \t]*"global":[ \t]*\{\}[ \t]*,?[ \t]*$/   { print NR " empty"; next }
    /^[ \t]*"global":[ \t]*\{/                   { print NR " other"; next }' "$1" 2>/dev/null)
  [ "$(printf '%s\n' "$found" | grep -c .)" -eq 1 ] || return 0
  case "$found" in *other) return 0 ;; esac
  printf '%s\n' "$found"
}

# patch_keys_add SRC DST OPEN FORM: DST is SRC with the hotkey appended as the last entry of the "global"
# section that opens on line OPEN. FORM "multi": the entries follow on their own lines (possibly none);
# FORM "empty": "global": {} on one line. Comma-safe: the previous last entry gets its comma, an empty
# object is opened up. Lines are emitted without a final newline (same_ending puts it back when SRC has one).
patch_keys_add() {
  KEYS_OPEN_LINE="$3" KEYS_FORM="$4" awk '
    function out(s) { if (n++) printf "\n"; printf "%s", s }
    function indent_of(s) { match(s, /^[ \t]*/); return substr(s, 1, RLENGTH) }
    NR == ENVIRON["KEYS_OPEN_LINE"] + 0 {
      if (ENVIRON["KEYS_FORM"] == "empty") {
        i = indent_of($0)
        out(i "\"global\": {"); out(i "  " ENVIRON["KEYS_ENTRY"])
        out(i "}" ($0 ~ /,[ \t]*$/ ? "," : ""))
        next
      }
      out($0); open_indent = indent_of($0); inside = 1; next
    }
    !inside { out($0); next }
    # The section closes at its own indentation (a deeper } closes the object of an entry).
    index($0, open_indent) == 1 && substr($0, length(open_indent) + 1) ~ /^\},?$/ {
      if (held_valid && held ~ /[^ \t]/) {
        h = held; sub(/[ \t]*$/, "", h); sub(/,$/, "", h)
        out(h ","); out(entry_indent ENVIRON["KEYS_ENTRY"])
      } else {
        if (held_valid) { out(held) }
        out(open_indent "  " ENVIRON["KEYS_ENTRY"])
      }
      out($0); inside = 0; held_valid = 0; next
    }
    # Every other line inside the section is held back, so the last entry can get its comma.
    {
      if (held_valid) { out(held) }
      held = $0; held_valid = 1; entry_indent = indent_of($0); next
    }
    END { if (inside && held_valid) out(held) }' "$1" > "$2"
}

# patch_keys_remove SRC DST: DST is SRC without every line whose value is "mod.open:branches" (the chord
# may differ), comma-safe: when the removed line was the last entry of its section, the new last entry
# loses the comma it no longer needs. Written like patch_keys_add.
patch_keys_remove() {
  awk '
    function out(s) { if (n++) printf "\n"; printf "%s", s }
    $0 ~ /^[ \t]*"[^"]*"[ \t]*:[ \t]*"mod\.open:branches"[ \t]*,?[ \t]*$/ {
      removed++
      if ($0 !~ /,[ \t]*$/ && held_valid) { h = held; sub(/[ \t]*$/, "", h); sub(/,$/, "", h); held = h }
      next
    }
    # Every other line is held back, so the entry before a removed last one can lose its comma.
    {
      if (held_valid) { out(held) }
      held = $0; held_valid = 1; next
    }
    END { if (held_valid) out(held) }' "$1" > "$2"
}

# same_ending SRC DST: DST was written line by line without a final newline; give it one when SRC has one.
same_ending() { [ -n "$(tail -c 1 "$1")" ] || printf '\n' >> "$2"; }

# verify_keys_shape SRC DST LINES: the computed keys.json has LINES more lines than SRC (negative when
# bindings were removed), every brace and bracket of SRC exactly as often, and pairs still balanced.
verify_keys_shape() {
  [ "$(line_count "$2")" -eq $(( $(line_count "$1") + $3 )) ] || fail "internal error: the computed keys.json has an unexpected number of lines, nothing was written"
  [ "$(count_chars "$2" '{')" -eq "$(count_chars "$1" '{')" ] || fail "internal error: the computed keys.json has an unexpected number of braces, nothing was written"
  [ "$(count_chars "$2" '}')" -eq "$(count_chars "$1" '}')" ] || fail "internal error: the computed keys.json has an unexpected number of braces, nothing was written"
  [ "$(count_chars "$2" '[')" -eq "$(count_chars "$1" '[')" ] || fail "internal error: the computed keys.json has an unexpected number of brackets, nothing was written"
  [ "$(count_chars "$2" ']')" -eq "$(count_chars "$1" ']')" ] || fail "internal error: the computed keys.json has an unexpected number of brackets, nothing was written"
  [ "$(count_chars "$2" '{')" -eq "$(count_chars "$2" '}')" ] || fail "internal error: the computed keys.json has unbalanced braces, nothing was written"
  [ "$(count_chars "$2" '[')" -eq "$(count_chars "$2" ']')" ] || fail "internal error: the computed keys.json has unbalanced brackets, nothing was written"
}

# stage_keys: compute the keys.json with the hotkey in $WORK_DIR/keys.json (the chord is free) and
# verify it. Returns 1, saying why, when keys.json is not in the shape this script edits.
stage_keys() {
  local open form lines
  open=$(keys_global_open "$KEYS_FILE")
  if [ -z "$open" ]; then
    echo "cannot find the \"global\" section of $KEYS_FILE as Herdr writes it; the hotkey is skipped. Add $KEYS_ENTRY to it yourself"
    return 1
  fi
  form=${open#* }
  case "$form" in multi) lines=1 ;; empty) lines=2 ;; esac # "global": {} becomes three lines
  patch_keys_add "$KEYS_FILE" "$WORK_DIR/keys.json" "${open%% *}" "$form" || fail "could not compute the keys.json with the hotkey"
  same_ending "$KEYS_FILE" "$WORK_DIR/keys.json"
  [ "$(count_lines_with "$KEYS_ENTRY" "$WORK_DIR/keys.json")" -eq 1 ] || fail "internal error: the hotkey is not in the computed keys.json exactly once, nothing was written"
  [ "$(count_lines_with "$KEYS_KEY" "$KEYS_FILE")" -eq 0 ] || fail "internal error: the chord was already bound, nothing was written"
  verify_keys_shape "$KEYS_FILE" "$WORK_DIR/keys.json" "$lines"
  return 0
}

# stage_keys_removal: the opposite, for uninstall: every binding to branches goes.
stage_keys_removal() {
  local removed
  removed=$(grep -cE "^[[:space:]]*\"[^\"]*\"[[:space:]]*:[[:space:]]*\"mod\.open:branches\"[[:space:]]*,?[[:space:]]*$" "$KEYS_FILE") || true
  [ "${removed:-0}" -ge 1 ] || fail "internal error: no binding to branches was found to remove, nothing was written"
  patch_keys_remove "$KEYS_FILE" "$WORK_DIR/keys.json" || fail "could not compute the keys.json without the hotkey"
  same_ending "$KEYS_FILE" "$WORK_DIR/keys.json"
  [ "$(count_lines_with "\"$KEYS_ACTION_NAME\"" "$WORK_DIR/keys.json")" -eq 0 ] || fail "internal error: a binding to branches is still in the computed keys.json, nothing was written"
  verify_keys_shape "$KEYS_FILE" "$WORK_DIR/keys.json" "$((0 - removed))"
}

# keys_rejected: after the hotkey was written, Herdr (which reads keys.json live) had its chance to
# refuse the file: a keys.json.error that appeared, or changed, since then says it did.
keys_rejected() {
  local now
  sleep 1
  [ -e "$KEYS_ERROR_FILE" ] || return 1
  now=$(cksum < "$KEYS_ERROR_FILE" 2>/dev/null)
  [ "$KEYS_ERROR_BEFORE" = absent ] || [ "$now" != "$KEYS_ERROR_BEFORE" ] || [ "$KEYS_ERROR_FILE" -nt "$WORK_DIR/keys-before" ]
}

# keys_taken_message: what to tell when cmd-shift-g is bound, but not to branches.
keys_taken_message() {
  local action
  action=$(keys_key_action "$KEYS_FILE")
  [ -n "$action" ] && [ "$action" != "$KEYS_ACTION_NAME" ] || return 0
  echo "cmd-shift-g is bound to $action, not to branches: left alone"
}

# --- The pieces of an install ------------------------------------------------------------------

# clone_js_needs_patch: true when the pane-header clone's main.js is missing or still the stock mod.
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

# branches_ok: true when mods/branches holds the plugin's files, byte for byte (nothing else in the
# folder counts: Herdr writes jsconfig.json and gpui-kit.d.ts there on the first load).
branches_ok() {
  local f
  [ -d "$BRANCHES_DIR" ] || return 1
  for f in $BRANCHES_FILES; do
    cmp -s "$BRANCHES_DIR/$f" "$PLUGIN_BRANCHES_DIR/$f" || return 1
  done
  return 0
}

# layout_patched: true when the pane header of my-layout points at the clone.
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

# stage_branches: assemble the branches mod in $WORK_DIR/branches from the plugin's files, plus whatever
# else lies in an installed mods/branches (Herdr's jsconfig.json and gpui-kit.d.ts, which are left alone).
stage_branches() {
  local f e
  rm -rf "$WORK_DIR/branches"
  mkdir "$WORK_DIR/branches" || fail "could not assemble the branches mod"
  for f in $BRANCHES_FILES; do
    cp "$PLUGIN_BRANCHES_DIR/$f" "$WORK_DIR/branches/$f" || fail "could not copy the plugin's $f"
    cmp -s "$WORK_DIR/branches/$f" "$PLUGIN_BRANCHES_DIR/$f" || fail "could not copy the plugin's $f"
  done
  if [ -d "$BRANCHES_DIR" ]; then
    for e in "$BRANCHES_DIR"/* "$BRANCHES_DIR"/.[!.]* "$BRANCHES_DIR"/..?*; do
      [ -e "$e" ] || continue
      case "${e##*/}" in mod.json | main.js | logic.js | repo.js | branch-sync.svg) continue ;; esac
      cp -R "$e" "$WORK_DIR/branches/" || fail "could not keep $e while replacing the branches mod"
    done
  fi
}

# place_branches: the assembled branches mod goes into mods/ in one go, through a hidden name Herdr
# ignores; a previous folder is set aside until the run is over (rollback-able, like every change).
place_branches() {
  TEMP_DIR="$HERDR_HOME/mods/.$BRANCHES_NAME.$$.tmp"
  rm -rf "$TEMP_DIR"
  mv "$WORK_DIR/branches" "$TEMP_DIR" || fail "could not move the branches mod into $HERDR_HOME/mods"
  if [ -e "$BRANCHES_DIR" ]; then
    BRANCHES_ASIDE="$HERDR_HOME/mods/.$BRANCHES_NAME.$$.old"
    mv "$BRANCHES_DIR" "$BRANCHES_ASIDE" || fail "could not set the previous branches mod aside"
  else
    CREATED_BRANCHES=1
  fi
  mv "$TEMP_DIR" "$BRANCHES_DIR" || fail "could not move the branches mod into place"
  TEMP_DIR=""
}

# --- What earlier versions left: the status bar -----------------------------------------------

# legacy_layouts: the names of the layouts that still point a block at the status-bar clone.
legacy_layouts() {
  local f
  for f in "$HERDR_HOME"/layouts/*.json; do
    [ -f "$f" ] || continue
    [ "$(count_lines_with "$LEGACY_LAYOUT_FROM" "$f")" -gt 0 ] && printf '%s\n' "${f##*/}" | sed 's/\.json$//'
  done
  return 0
}

# legacy_present: true when something of the status-bar install is left: the clone, or a layout
# block pointing at it.
legacy_present() { [ -e "$LEGACY_DIR" ] || [ -n "$(legacy_layouts)" ]; }

# stash_path NAME: a free mods-old/<name>.old-<time> path (the folder is made when missing).
stash_path() {
  local stash n=1
  mkdir -p "$OLD_MODS_DIR" || fail "cannot create $OLD_MODS_DIR"
  stash="$OLD_MODS_DIR/$1.old-$(date +%Y%m%d-%H%M%S)"
  while [ -e "$stash" ]; do stash="$OLD_MODS_DIR/$1.old-$(date +%Y%m%d-%H%M%S)-$n"; n=$((n + 1)); done
  printf '%s\n' "$stash"
}

# retire_legacy keep|delete: what this plugin left before the pane header goes. Every layout block
# that still points at the status-bar clone returns to the stock workspace-status mod; the clone
# itself leaves mods/ — kept under mods-old/ (keep), or deleted once the run is verified (delete).
# Each step is tracked, so a rollback puts it all back. Says what it did.
retire_legacy() {
  local name f done=""
  [ -e "$LEGACY_DIR" ] || [ -n "$(legacy_layouts)" ] || return 0
  for name in $(legacy_layouts); do
    f="$HERDR_HOME/layouts/$name.json"
    # Computed and verified outside the Herdr home first, like every edit.
    LAYOUT_FROM="$LEGACY_LAYOUT_FROM" LAYOUT_TO="$LEGACY_LAYOUT_TO" patch_layout "$f" "$WORK_DIR/legacy-$name.json" \
      || fail "could not compute $f without its status-bar block"
    [ "$(count_lines_with "$LEGACY_LAYOUT_FROM" "$WORK_DIR/legacy-$name.json")" -eq 0 ] || fail "internal error: $LEGACY_LAYOUT_FROM is still in the computed $f, nothing was written"
    cp "$f" "$WORK_DIR/legacy-$name.json.bak" || fail "could not back up $f"
    LEGACY_LAYOUTS="$LEGACY_LAYOUTS$name "
    replace_file "$WORK_DIR/legacy-$name.json" "$f" || fail "could not write $f"
    done="$done layouts/$name.json points at workspace-status again,"
  done
  if [ -e "$LEGACY_DIR" ]; then
    if [ "$1" = keep ]; then
      LEGACY_ASIDE=$(stash_path "$LEGACY_MOD_NAME")
      [ -n "$LEGACY_ASIDE" ] || fail "cannot make a place under $OLD_MODS_DIR for $LEGACY_DIR"
    else
      LEGACY_ASIDE="$HERDR_HOME/mods/.$LEGACY_MOD_NAME.$$.old"
    fi
    mv "$LEGACY_DIR" "$LEGACY_ASIDE" || { LEGACY_ASIDE=""; fail "could not move $LEGACY_DIR out of mods/"; }
    if [ "$1" = keep ]; then
      echo "retired the status-bar clone of an earlier version of this plugin: kept at $LEGACY_ASIDE (safe to delete)"
    else
      done="$done the status-bar clone of an earlier version is removed,"
    fi
  fi
  [ -z "$done" ] || echo "retired the status-bar install of an earlier version of this plugin:${done%,}"
}

# --- The agent note ----------------------------------------------------------------------------

# with_script_dir: copy stdin to stdout with every @@SCRIPT_DIR@@ replaced by the script's own directory.
# ENVIRON (not awk -v): a path is taken literally, backslashes and ampersands included.
with_script_dir() {
  awk -v p='@@SCRIPT_DIR@@' '{ while ((i = index($0, p)) > 0) $0 = substr($0, 1, i - 1) ENVIRON["SCRIPT_DIR"] substr($0, i + length(p)); print }'
}

# note_text: the plugin's block for the agent notes, the script's own directory in place of its placeholder.
note_text() {
  cat <<'NOTE' | with_script_dir
<!-- branch-switch start -->
## Pane headers: click the branch name to switch branches (branch-switch)

- Herdr desktop 0.1.20 or newer: its stock `main` layout has no status row, and every pane has a
  header mod (`sheet-pane`). This plugin makes the branch name in that header clickable.
- `mods/my-sheet-pane` is a clone of the stock `sheet-pane` mod with four small edits in `main.js`
  (an import, an `init`/`close` pair, a context for `render`, the `folder · branch` line);
  everything else lives in `pane-branch.js` next to it, with `readers.js` (one git reader per
  worktree, shared by every pane that shows it) and the shared `logic.js` and `repo.js`. The name is
  read from git, shows `*` (uncommitted changes) and `↑N ↓M` (ahead/behind), a short SHA on a
  detached HEAD; a click focuses the pane and opens `branches` for that pane's repository, hanging
  below the header (above it when the window is too short, or the header sits at the pane's bottom).
- `mods/branches` is the plugin's own mod (not a clone): the popup list of branches with a filter
  and a fetch button (`branch-sync.svg` beside it), and the palette entry "Switch branch…". Opened
  by the hotkey or the palette it lists the focused pane's repository, else the active space's
  first terminal. The hotkey is the `cmd-shift-g` binding in `keys.json` (`mod.open:branches`),
  which the installer wrote only when the chord was free.
- `layouts/my-layout.json` has its pane header pointed at the clone (`"mod": "my-sheet-pane"`, the
  `mod` of `content.pane.header`). The layout is shared with files-drag and space-folder, whose
  blocks (`my-files`, the Spaces part) this plugin leaves alone.
- Both mods belong to the user: Herdr never updates them. The clone was made by Herdr's own
  `mod.clone`, which the script re-runs after checking it is missing.
- Earlier versions of this plugin patched the status bar (`mods/my-workspace-status`, a layout
  block pointing at it): the installer retires what is left of that, keeping the old clone under
  `mods-old/my-workspace-status.old-<time>`.
- Install (idempotent): `bash "@@SCRIPT_DIR@@/install.sh"`, or with the TUI plugin installed
  `herdr plugin action invoke branch-switch.install`. The path is the script's own directory: the
  `branch-switch` folder of a clone of `ablinovsibset-spec/herdr-plugins`, or the installed plugin
  directory; after a plugin update or reinstall it may change (`herdr plugin list`).
- Refresh after a Herdr or plugin update (re-creates `mods/my-sheet-pane` from the current stock
  mod and re-applies the edits, the previous clone kept as `mods-old/my-sheet-pane.old-<time>`;
  replaces `mods/branches` with the plugin's copy; the layout is not touched):
  `bash "@@SCRIPT_DIR@@/install.sh" refresh`, or `herdr plugin action invoke branch-switch.refresh`.
- Uninstall (returns the pane header to `sheet-pane`, removes the `cmd-shift-g` binding when it
  opens `branches`, deletes both mod folders and this block; `my-layout` and the other plugins'
  blocks stay):
  `bash "@@SCRIPT_DIR@@/install.sh" uninstall`, or `herdr plugin action invoke branch-switch.uninstall`.
- If the script says the anchor was not found, Herdr's stock mod or layout changed: the script needs
  a new anchor. Do not patch stock files (Herdr rewrites them on every start).
- Rollback without uninstall: `herdr-app do layout.switch '{"name":"main"}'` (or Herdr's
  `ctrl-alt-shift-escape`). The mods stay installed there, so the hotkey and the palette entry still
  open the list.
<!-- branch-switch end -->
NOTE
}

# note_failed: the note could not be written. The install is done and verified by Herdr, so this does
# not undo it; the notes file is put back as it was, and the run fails.
note_failed() {
  if [ -z "$NOTE_BACKUP" ]; then
    rm -f "$NOTES_FILE"
  else
    restore_file "$NOTE_BACKUP" "$NOTES_FILE"
  fi
  NOTE_CHANGED=0 NOTE_BACKUP=""
  printf 'install.sh: error: could not write the note to %s\n' "$NOTES_FILE" >&2
  exit 1
}

# extract_note SRC DST: the block from NOTE_START to NOTE_END (both inclusive). Returns 1 when the
# end marker is missing after the start marker.
extract_note() {
  awk '
    $0 == ENVIRON["NOTE_START"] { inside = 1 }
    inside { print }
    inside && $0 == ENVIRON["NOTE_END"] { found = 1; exit }
    END { if (!found) exit 1 }' "$1" > "$2"
}

# write_note: the marked block in the agent's notes, once. Appended when absent; a block of ours that
# is already there with this text is left alone (a re-run never touches the file); one with another
# text (an earlier version's) is replaced by this one, at the end of the file. Never a duplicate,
# never another line of the file.
write_note() {
  local base="$NOTES_FILE" replace=0
  if [ -f "$NOTES_FILE" ] && grep -qF "$NOTE_START" "$NOTES_FILE"; then
    if ! extract_note "$NOTES_FILE" "$WORK_DIR/note-current"; then
      echo "cannot find the end of this plugin's block in $NOTES_FILE (at $NOTE_END): the note is left as it is"
      return 0
    fi
    if [ "$(cat "$WORK_DIR/note-current")" = "$(note_text)" ]; then return 0; fi
    if ! remove_note "$NOTES_FILE" "$WORK_DIR/AGENTS.without"; then
      echo "cannot find this plugin's block in $NOTES_FILE (from $NOTE_START to $NOTE_END): the note is left as it is"
      return 0
    fi
    same_ending "$NOTES_FILE" "$WORK_DIR/AGENTS.without"
    base="$WORK_DIR/AGENTS.without"
    replace=1
  fi
  if [ -f "$base" ]; then
    cp "$base" "$WORK_DIR/AGENTS.local.md.bak" || note_failed
    NOTE_BACKUP="$WORK_DIR/AGENTS.local.md.bak"
  else
    NOTE_BACKUP=""
  fi
  NOTE_CHANGED=1
  {
    [ -f "$base" ] && [ -s "$base" ] && printf '\n'
    note_text
  } >> "$base" || note_failed
  if [ "$replace" = 1 ]; then replace_file "$base" "$NOTES_FILE" || note_failed; fi
  NOTE_CHANGED=0 NOTE_BACKUP=""
  if [ "$replace" = 1 ]; then echo "replaced this plugin's note in $NOTES_FILE"; else echo "appended the note to $NOTES_FILE"; fi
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

# finish_run: install and refresh are done and verified by Herdr. From here on a failure must not
# undo the work (the changes are forgotten), then the agent note is written.
finish_run() {
  forget_changes
  write_note
}

# --- install -----------------------------------------------------------------------------------

install_branch_switch() {
  local need_js=0 need_helpers=0 need_branches=0 need_layout=0 need_keys=0 need_legacy=0 did_work=0 switch_layout=0 action keys_state

  # What is in place, by the files this plugin owns (never by a folder's listing: Herdr adds files).
  if [ -d "$CLONE_DIR" ]; then
    [ -f "$CLONE_JS" ] || fail "$CLONE_JS is missing: mods/$CLONE_MOD_NAME is not a working clone. Remove the folder and re-run, or run 'install.sh refresh'"
    [ "$(clone_js_state "$CLONE_JS")" != other ] || fail "$CLONE_JS is neither the stock mod nor this plugin's edit; run refresh to re-create the clone from the current stock mod (nothing was written)"
  fi
  clone_js_needs_patch && need_js=1
  helpers_needed && need_helpers=1
  branches_ok || need_branches=1
  layout_patched || need_layout=1
  # The hotkey: free, ours (some chord opens branches), taken by another action, or no file to write to.
  if [ -f "$KEYS_FILE" ]; then
    action=$(keys_key_action "$KEYS_FILE")
    if [ -n "$action" ]; then
      if [ "$action" = "$KEYS_ACTION_NAME" ]; then keys_state=ours; else keys_state="taken:$action"; fi
    elif keys_bound_to_branches "$KEYS_FILE"; then
      keys_state=ours
    else
      keys_state=free
    fi
  else
    keys_state=missing
  fi
  [ "$keys_state" = free ] && need_keys=1
  # What an earlier version left behind is work too, even when everything of this version is in place.
  legacy_present && need_legacy=1
  did_work="$need_js$need_helpers$need_branches$need_layout$need_keys$need_legacy"

  if [ "$did_work" = "000000" ]; then
    # Everything is in place: change nothing, switch nothing.
    echo "already installed: mods/$CLONE_MOD_NAME, mods/$BRANCHES_NAME and layouts/$CLONE_LAYOUT_NAME.json are in place, nothing to do"
  else
    pre_flight
    # Validate the anchors on the stock sources before creating anything.
    if [ "$need_js" = 1 ]; then require_mod_anchors "$STOCK_MOD_JS"; fi
    if [ "$need_layout" = 1 ]; then
      require_text "$LAYOUT_ANCHOR" "$STOCK_LAYOUT"
      # A layout clone made from an older Herdr has no pane header mod to point at the clone: said
      # here, before anything is created.
      if [ -f "$CLONE_LAYOUT" ] && [ "$(count_lines_with "$LAYOUT_ANCHOR" "$CLONE_LAYOUT")" -eq 0 ]; then
        fail "anchor not found in $CLONE_LAYOUT ($LAYOUT_ANCHOR): $(layout_clone_reason "$CLONE_LAYOUT")"
      fi
    fi

    # What an earlier version left goes first, so Herdr never loads two branch names at once and the
    # layout edit below is computed from the layout as it is after that (tracked: a rollback brings
    # it all back).
    if [ "$need_legacy" = 1 ]; then retire_legacy keep; fi

    if [ ! -d "$CLONE_DIR" ]; then
      CREATED_CLONE=1
      herdr_clone mod "$STOCK_MOD_NAME" "$CLONE_MOD_NAME"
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
    if [ "$need_branches" = 1 ]; then stage_branches; fi
    if [ "$need_layout" = 1 ]; then
      compute_patched_layout "$CLONE_LAYOUT"
      [ "$CREATED_LAYOUT" = 1 ] || cp "$CLONE_LAYOUT" "$WORK_DIR/my-layout.json.bak" || fail "could not back up $CLONE_LAYOUT"
    fi
    if [ "$need_keys" = 1 ]; then
      if stage_keys; then
        cp "$KEYS_FILE" "$WORK_DIR/keys.json.bak" || fail "could not back up $KEYS_FILE"
      else
        need_keys=0 # keys.json is not in the shape this script edits: skipped, said above
      fi
    fi
    # A run that installed or repaired a piece of this version ends on the layout clone (below); one
    # that only retired an earlier version's leftovers switches nothing.
    [ "$need_js$need_helpers$need_branches$need_layout$need_keys" = "00000" ] || switch_layout=1

    # Write atomically. The clone's helpers go in before its main.js, which imports them: a load whose
    # relative import is missing fails (Herdr keeps the previous version and lists the error).
    write_helpers
    if [ "$need_js" = 1 ]; then
      PATCHED_CLONE=1
      replace_file "$WORK_DIR/clone-main.js" "$CLONE_JS" || fail "could not write $CLONE_JS"
    fi
    if [ "$need_branches" = 1 ]; then place_branches; fi
    if [ "$need_layout" = 1 ]; then
      PATCHED_LAYOUT=1
      replace_file "$WORK_DIR/my-layout.json" "$CLONE_LAYOUT" || fail "could not write $CLONE_LAYOUT"
    fi
    if [ "$need_keys" = 1 ]; then
      if [ -e "$KEYS_ERROR_FILE" ]; then KEYS_ERROR_BEFORE=$(cksum < "$KEYS_ERROR_FILE"); else KEYS_ERROR_BEFORE=absent; fi
      touch "$WORK_DIR/keys-before"
      PATCHED_KEYS=1
      replace_file "$WORK_DIR/keys.json" "$KEYS_FILE" || fail "could not write $KEYS_FILE"
      echo "bound cmd-shift-g to $KEYS_ACTION_NAME in keys.json"
    fi
    if [ "$switch_layout" = 1 ]; then
      echo "installed: click the branch name in a pane's header to switch branches (layout $CLONE_LAYOUT_NAME)"
    fi
  fi
  case "$keys_state" in
    taken:*) echo "cmd-shift-g is taken (bound to ${keys_state#taken:}); add $KEYS_ENTRY to keys.json yourself" ;;
    missing) echo "$KEYS_FILE does not exist, the hotkey is skipped: add $KEYS_ENTRY to the \"global\" section of a keys.json yourself" ;;
  esac

  # Herdr's own word on the result, in both paths: both mods checked (exit code only), then the status,
  # then a note when the layout clone is older than the running Herdr.
  check_mod "$CLONE_DIR"
  check_mod "$BRANCHES_DIR"
  show_status
  version_check
  # Herdr reads keys.json live: by now it has refused the file if it does not accept the binding.
  if [ "$need_keys" = 1 ] && keys_rejected; then
    fail "Herdr rejected keys.json with the hotkey ($(oneline "$KEYS_ERROR_FILE")): keys.json is restored. Add $KEYS_ENTRY to it yourself, then re-run install"
  fi
  # This run repaired or installed a piece: the user must end on the clone, whichever piece it was.
  if [ "$switch_layout" = 1 ]; then ensure_layout_shown; fi
  finish_run
}

# --- refresh -----------------------------------------------------------------------------------
# Re-create only the pane-header clone, from the current stock sheet-pane mod (it changed with a
# Herdr update). The previous clone is set aside under mods-old/ (outside mods/, which Herdr scans); the
# layout clone is not touched, so manual layout edits survive. The branches mod gets this plugin's copy
# (the plugin may have been updated too). What an earlier version left is retired on the way.
refresh_clone() {
  local stash
  [ -d "$CLONE_DIR" ] || fail "nothing to refresh, run install first: $CLONE_DIR does not exist"
  pre_flight
  require_mod_anchors "$STOCK_MOD_JS"

  retire_legacy keep
  stash=$(stash_path "$CLONE_MOD_NAME")
  [ -n "$stash" ] || fail "cannot make a place under $OLD_MODS_DIR for the previous clone"
  STASHED_CLONE="$stash"
  mv "$CLONE_DIR" "$stash" || { STASHED_CLONE=""; fail "could not move $CLONE_DIR aside to $stash"; }
  echo "previous clone kept at $stash"

  CREATED_CLONE=1
  herdr_clone mod "$STOCK_MOD_NAME" "$CLONE_MOD_NAME"
  [ -f "$CLONE_JS" ] || fail "Herdr did not create $CLONE_JS"
  compute_patched_clone "$CLONE_JS"
  if ! branches_ok; then stage_branches; fi
  stage_helpers

  write_helpers
  replace_file "$WORK_DIR/clone-main.js" "$CLONE_JS" || fail "could not write $CLONE_JS"
  if [ -d "$WORK_DIR/branches" ]; then place_branches; fi

  check_mod "$CLONE_DIR"
  check_mod "$BRANCHES_DIR"
  show_status
  version_check
  finish_run
  echo "refreshed: mods/$CLONE_MOD_NAME was re-created from the current stock $STOCK_MOD_NAME mod and patched; mods/$BRANCHES_NAME is this plugin's copy"
}

# --- uninstall ---------------------------------------------------------------------------------
# Return what install changed, nothing else: the pane header of my-layout goes back to the stock mod
# (only while it points at the clone), the hotkey goes when it opens branches, both mod folders and the
# agent note go, and so does whatever an earlier version left. my-layout and my-files may belong to
# files-drag: never re-created, never switched away from.
uninstall_branch_switch() {
  local need_layout=0 need_keys=0 need_clone=0 need_branches=0 need_note=0 need_legacy=0 did_work=0 done=""

  if [ -f "$CLONE_LAYOUT" ] && [ "$(count_lines_with "$LAYOUT_REPLACEMENT" "$CLONE_LAYOUT")" -gt 0 ]; then need_layout=1; fi
  if [ -f "$KEYS_FILE" ] && keys_bound_to_branches "$KEYS_FILE"; then need_keys=1; fi
  [ -e "$CLONE_DIR" ] && need_clone=1
  [ -e "$BRANCHES_DIR" ] && need_branches=1
  if [ -f "$NOTES_FILE" ] && grep -qF "$NOTE_START" "$NOTES_FILE"; then need_note=1; fi
  legacy_present && need_legacy=1
  did_work="$need_layout$need_keys$need_clone$need_branches$need_note$need_legacy"

  pre_flight
  if [ "$did_work" = "000000" ]; then
    echo "nothing to uninstall: neither mods/$CLONE_MOD_NAME nor mods/$BRANCHES_NAME, their pane-header block, hotkey or note is in $HERDR_HOME"
  else
    # What an earlier version left goes first (tracked: a rollback brings it back), so the layout
    # edit is computed from the layout as it is after that.
    if [ "$need_legacy" = 1 ]; then
      retire_legacy delete
      done="$done the status-bar install of an earlier version is gone,"
    fi
    # Compute every edit outside the Herdr home and validate it before anything is replaced.
    if [ "$need_layout" = 1 ]; then
      LAYOUT_FROM="$LAYOUT_REPLACEMENT" LAYOUT_TO="$LAYOUT_ANCHOR"
      compute_patched_layout "$CLONE_LAYOUT"
      cp "$CLONE_LAYOUT" "$WORK_DIR/my-layout.json.bak" || fail "could not back up $CLONE_LAYOUT"
    fi
    if [ "$need_keys" = 1 ]; then
      stage_keys_removal
      cp "$KEYS_FILE" "$WORK_DIR/keys.json.bak" || fail "could not back up $KEYS_FILE"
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

    # Write. The layout and the hotkey first (they pointed at the folders), then the folders, set aside
    # until the run is over, then the note.
    if [ "$need_layout" = 1 ]; then
      REMOVED_LAYOUT_REF=1
      replace_file "$WORK_DIR/my-layout.json" "$CLONE_LAYOUT" || fail "could not write $CLONE_LAYOUT"
      done="$done the pane-header block of layouts/$CLONE_LAYOUT_NAME.json points at $STOCK_MOD_NAME again,"
    fi
    if [ "$need_keys" = 1 ]; then
      REMOVED_KEYS=1
      replace_file "$WORK_DIR/keys.json" "$KEYS_FILE" || fail "could not write $KEYS_FILE"
      done="$done the hotkey is removed from keys.json,"
    fi
    if [ "$need_clone" = 1 ]; then
      CLONE_ASIDE="$HERDR_HOME/mods/.$CLONE_MOD_NAME.$$.old"
      mv "$CLONE_DIR" "$CLONE_ASIDE" || { CLONE_ASIDE=""; fail "could not remove $CLONE_DIR"; }
    fi
    if [ "$need_branches" = 1 ]; then
      BRANCHES_ASIDE="$HERDR_HOME/mods/.$BRANCHES_NAME.$$.old"
      mv "$BRANCHES_DIR" "$BRANCHES_ASIDE" || { BRANCHES_ASIDE=""; fail "could not remove $BRANCHES_DIR"; }
    fi
    if [ "$need_clone$need_branches" != "00" ]; then done="$done mods/$CLONE_MOD_NAME and mods/$BRANCHES_NAME are removed,"; fi
    if [ "$need_note" = 1 ]; then
      NOTE_CHANGED=1 NOTE_BACKUP="$WORK_DIR/AGENTS.local.md.bak"
      replace_file "$WORK_DIR/AGENTS.local.md" "$NOTES_FILE" || fail "could not write $NOTES_FILE"
      done="$done the agent note is removed,"
    fi
    echo "uninstalled:${done%,}"
  fi
  keys_taken_message
  show_status
  forget_changes
}

# --- main --------------------------------------------------------------------------------------
case "$MODE" in
  install) install_branch_switch ;;
  refresh) refresh_clone ;;
  uninstall) uninstall_branch_switch ;;
esac
