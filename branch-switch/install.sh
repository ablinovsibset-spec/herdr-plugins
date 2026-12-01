#!/usr/bin/env bash
# branch-switch (a plugin of ablinovsibset-spec/herdr-plugins): click the branch name in the Herdr desktop
# status bar to switch branches from a popup list; also by the hotkey cmd-shift-g and the palette.
#
# Usage: install.sh [install|refresh|uninstall]
#   install    (default) clone the stock workspace-status mod and main layout through Herdr, patch the
#              status-bar clone, put the plugin's branches mod next to it, bind the hotkey when it is
#              free, show the cloned layout (idempotent)
#   refresh    re-create the status-bar clone from the current stock mod and re-apply the patch; replace
#              the branches mod with this plugin's copy
#   uninstall  return the status bar to the stock mod, remove the hotkey and both mod folders
#   --help     show this help
# Works with HERDR_APP_HOME when set, otherwise ~/.config/herdr-app. Bash 3.2 + BSD awk/grep/sed only.

set -u

# --- Rollback state ----------------------------------------------------------------------------
# What this run has changed in the Herdr home so far. Set right BEFORE each change, so a failure in
# the middle of a change still restores a sane state. Herdr keeps working on the last working version.
CREATED_CLONE=0      # this run cloned mods/my-workspace-status
CREATED_LAYOUT=0     # this run cloned layouts/my-layout.json
STASHED_CLONE=""     # refresh: where the previous status-bar clone was moved to
PATCHED_CLONE=0      # this run replaced the clone's main.js (backup: $WORK_DIR/clone-main.js.bak)
HELPERS_BEFORE=""    # this run wrote the clone's helper files: "name=present|absent ..." for each
PATCHED_LAYOUT=0     # this run replaced layouts/my-layout.json (backup: $WORK_DIR/my-layout.json.bak)
BRANCHES_ASIDE=""    # install/refresh: where a previous mods/branches was moved to before the new one
CREATED_BRANCHES=0   # ... or 1 when there was none (the folder is new)
PATCHED_KEYS=0       # this run replaced keys.json (backup: $WORK_DIR/keys.json.bak)
NOTE_CHANGED=0       # this run appended the note to AGENTS.local.md, or uninstall removed the block
NOTE_BACKUP=""       # ... the file as it was before ("" NOTE_CHANGED aside: it did not exist)
REMOVED_LAYOUT_REF=0 # uninstall: this run returned the status block to workspace-status (backup as above)
REMOVED_KEYS=0       # uninstall: this run removed the binding from keys.json (backup as above)
CLONE_ASIDE=""       # uninstall: where mods/my-workspace-status was moved to
TEMP_FILE=""         # a hidden temporary file in the Herdr home on its way onto a target (replace_file)
TEMP_DIR=""          # a hidden temporary folder in mods/ on its way onto mods/branches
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

# rollback: best-effort restore of everything this run changed; never fails itself.
rollback() {
  local item name state
  if [ "$CREATED_CLONE$CREATED_LAYOUT$PATCHED_CLONE$PATCHED_LAYOUT$CREATED_BRANCHES$SHOWN_CHANGED$REMOVED_LAYOUT_REF$REMOVED_KEYS$NOTE_CHANGED" = "00000000000" ] \
     && [ -z "$STASHED_CLONE$BRANCHES_ASIDE$PATCHED_KEYS$CLONE_ASIDE$TEMP_FILE$TEMP_DIR$HELPERS_BEFORE" ]; then
    return 0
  fi
  echo "rolling back: restoring $HERDR_HOME to the state before this run" >&2
  if [ "$SHOWN_CHANGED" = 1 ]; then
    if [ -z "$SHOWN_BEFORE" ]; then
      echo "rollback: the layout shown before this run is unknown; check 'herdr-app status' and switch if needed" >&2
    elif [ "$SHOWN_BEFORE" != "$CLONE_LAYOUT_NAME" ] && ! herdr-app do layout.switch "{\"name\":\"$SHOWN_BEFORE\"}" >/dev/null 2>&1; then
      echo "rollback: could not show layout $SHOWN_BEFORE again; run: herdr-app do layout.switch '{\"name\":\"$SHOWN_BEFORE\"}'" >&2
    fi
  fi
  if [ "$NOTE_CHANGED" = 1 ]; then
    if [ -z "$NOTE_BACKUP" ]; then
      rm -f "$NOTES_FILE"
    elif ! replace_file "$NOTE_BACKUP" "$NOTES_FILE"; then
      KEEP_WORK_DIR=1
      echo "rollback: could not restore $NOTES_FILE, the backup is kept at $NOTE_BACKUP" >&2
    fi
  fi
  if [ "$REMOVED_KEYS$PATCHED_KEYS" != "00" ]; then
    if ! replace_file "$WORK_DIR/keys.json.bak" "$KEYS_FILE"; then
      KEEP_WORK_DIR=1
      echo "rollback: could not restore $KEYS_FILE, the backup is kept at $WORK_DIR/keys.json.bak" >&2
    fi
  fi
  if [ -n "$CLONE_ASIDE" ]; then
    rm -rf "$CLONE_DIR"
    mv "$CLONE_ASIDE" "$CLONE_DIR" || echo "rollback: the status-bar clone is kept at $CLONE_ASIDE; move it back to $CLONE_DIR" >&2
  elif [ "$STASHED_CLONE" != "" ]; then
    rm -rf "$CLONE_DIR"
    mv "$STASHED_CLONE" "$CLONE_DIR" || echo "rollback: the previous status-bar clone is kept at $STASHED_CLONE; move it back to $CLONE_DIR" >&2
  elif [ "$CREATED_CLONE" = 1 ]; then
    rm -rf "$CLONE_DIR"
  else
    if [ -n "$HELPERS_BEFORE" ]; then
      for item in $HELPERS_BEFORE; do
        name=${item%%=*}; state=${item#*=}
        if [ "$state" = present ]; then
          replace_file "$WORK_DIR/clone-$name.bak" "$CLONE_DIR/$name" || echo "rollback: could not restore $CLONE_DIR/$name, the backup is kept at $WORK_DIR/clone-$name.bak" >&2
        else
          rm -f "$CLONE_DIR/$name"
        fi
      done
    fi
    if [ "$PATCHED_CLONE" = 1 ]; then
      if ! replace_file "$WORK_DIR/clone-main.js.bak" "$CLONE_JS"; then
        KEEP_WORK_DIR=1
        echo "rollback: could not restore $CLONE_JS, the backup is kept at $WORK_DIR/clone-main.js.bak" >&2
      fi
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
    rm -rf "$CLONE_LAYOUT"
  elif [ "$PATCHED_LAYOUT$REMOVED_LAYOUT_REF" != "00" ]; then
    if ! replace_file "$WORK_DIR/my-layout.json.bak" "$CLONE_LAYOUT"; then
      KEEP_WORK_DIR=1
      echo "rollback: could not restore $CLONE_LAYOUT, the backup is kept at $WORK_DIR/my-layout.json.bak" >&2
    fi
  fi
  [ -z "$TEMP_FILE" ] || rm -f "$TEMP_FILE"
  return 0
}

# forget_changes: the mode worked and was verified by Herdr; from here on a failure must not undo it
# (e.g. a note that cannot be written). What was set aside for a rollback is deleted for real now.
forget_changes() {
  rm -rf "$BRANCHES_ASIDE" "$CLONE_ASIDE" 2>/dev/null
  CREATED_CLONE=0 CREATED_LAYOUT=0 STASHED_CLONE="" PATCHED_CLONE=0 HELPERS_BEFORE="" PATCHED_LAYOUT=0
  BRANCHES_ASIDE="" CREATED_BRANCHES=0 PATCHED_KEYS=0 REMOVED_LAYOUT_REF=0 REMOVED_KEYS=0 CLONE_ASIDE=""
  NOTE_CHANGED=0 NOTE_BACKUP=""
  TEMP_FILE="" SHOWN_CHANGED=0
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

  install    (default) Clone the stock Herdr workspace-status mod and main layout through Herdr and
             patch the status-bar clone so the branch name opens the branches popup; put the plugin's
             branches mod next to it; bind cmd-shift-g when the chord is free; show the cloned layout.
             Re-running it changes nothing when everything is already in place.
  refresh    After a Herdr or plugin update: re-create the status-bar clone from the current stock mod
             and re-apply the patch (the previous clone is kept under mods-old/); replace the branches
             mod with this plugin's copy. The layout clone is left alone.
  uninstall  Return the status block of my-layout to the stock workspace-status mod, remove cmd-shift-g
             when it opens branches, delete mods/my-workspace-status and mods/branches and the agent
             note. my-layout itself and my-files (files-drag) are left alone.

Home: $HERDR_APP_HOME or ~/.config/herdr-app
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

command -v herdr-app > /dev/null 2>&1 || fail "herdr-app is not on PATH: install Herdr desktop (0.1.18 or newer) or add it to PATH"
[ -d "$HERDR_HOME" ] || fail "Herdr home $HERDR_HOME does not exist (HERDR_APP_HOME): start Herdr desktop once, or point HERDR_APP_HOME at its home"

# --- What gets patched -------------------------------------------------------------------------

STOCK_MOD_DIR="$HERDR_HOME/mods/workspace-status"
STOCK_MOD_JS="$STOCK_MOD_DIR/main.js"
STOCK_LAYOUT="$HERDR_HOME/layouts/main.json"
CLONE_MOD_NAME=my-workspace-status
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

# The plugin's own files: the branches mod (copied whole) and the helpers the status-bar clone imports.
PLUGIN_BRANCHES_DIR="$SCRIPT_DIR/mods/branches"
PLUGIN_HELPER="$SCRIPT_DIR/mods/my-workspace-status/branch-label.js"
PLUGIN_LOGIC="$PLUGIN_BRANCHES_DIR/logic.js"
PLUGIN_REPO="$PLUGIN_BRANCHES_DIR/repo.js"
BRANCHES_FILES="mod.json main.js logic.js repo.js"
CLONE_HELPERS="branch-label.js logic.js repo.js"
REFERENCE_CLONE_JS="$SCRIPT_DIR/reference/my-workspace-status.main.js"

# The status-bar edit: three whole-line anchors of the stock workspace-status/main.js (l.3, l.17, l.25 on
# 0.1.18), each occurring exactly once. The clone gains an import, an init/close pair that creates the
# clickable label once, and the stock branch-label line swapped for the label's own elements. Everything
# new lives in branch-label.js; matched with grep -xFc and applied with $0 == in awk, so no escaping.
export MOD_ANCHOR_IMPORT='import { spaces, agents, theme, run, window, keys } from "herdr";'
export MOD_ANCHOR_RENDER='  render() {'
export MOD_ANCHOR_LABEL='      .when(Boolean(space?.branch), el => el.child(label("branch", space.branch)))'
export MOD_INSERT_IMPORT='import { BranchLabel } from "./branch-label.js";'
export MOD_INSERT_INIT='  init(_props, cx) {
    this.branchLabel = new BranchLabel(cx);
  }

  close(cx) {
    this.branchLabel?.stop();
  }

'
export MOD_INIT_LINE='  init(_props, cx) {'
export MOD_CREATE_LINE='    this.branchLabel = new BranchLabel(cx);'
export MOD_CLOSE_LINE='  close(cx) {'
export MOD_STOP_LINE='    this.branchLabel?.stop();'
export MOD_REPLACEMENT_LABEL='      .children(this.branchLabel.render(space, label, t))'
# The status block of the stock main layout (and of a clone of it) keeps its id ("status") and only
# points at the mod clone. Herdr re-serialises cloned layouts, so never anchor on more than this line.
export LAYOUT_ANCHOR='"mod": "workspace-status"'
export LAYOUT_REPLACEMENT='"mod": "my-workspace-status"'
# The hotkey, in the string form keys.json uses for mod.open (like "cmd-p": "mod.open:picker").
export KEYS_KEY='"cmd-shift-g"'
export KEYS_ACTION='"mod.open:branches"'
export KEYS_ENTRY='"cmd-shift-g": "mod.open:branches"'
export NOTE_START='<!-- branch-switch start -->'
export NOTE_END='<!-- branch-switch end -->'

# Scratch space for Herdr output, patched files and backups: outside the Herdr home, which Herdr watches.
WORK_DIR=$(mktemp -d "${TMPDIR:-/tmp}/herdr-branch-switch.XXXXXX") || fail "cannot create a temporary directory"
trap '[ "$KEEP_WORK_DIR" = 1 ] || rm -rf "$WORK_DIR"' EXIT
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
  run_herdr do "$1" "$2"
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
  [ "$HERDR_RC" -eq 0 ] || fail "Herdr's check of $1 failed (herdr-app check exited $HERDR_RC): $(oneline "$WORK_DIR/out") $(oneline "$WORK_DIR/err"). To rebuild the status-bar clone from the current stock mod: bash \"$SCRIPT_DIR/install.sh\" refresh"
}

# show_status: print Herdr's status; a failing status is a failing run.
show_status() {
  herdr_status
  [ "$HERDR_RC" -eq 0 ] || fail "Herdr's status failed (herdr-app status exited $HERDR_RC): $(oneline "$WORK_DIR/out") $(oneline "$WORK_DIR/err")"
  cat "$WORK_DIR/out"
}

# --- main --------------------------------------------------------------------------------------
case "$MODE" in
  install) echo "install: not implemented yet" ;;
esac
