#!/usr/bin/env bash
# space-folder (a plugin of ablinovsibset-spec/herdr-plugins): the "+" of the Herdr desktop spaces
# sidebar and the cmd-n hotkey ask which folder the new space lives in, instead of always taking the
# focused terminal's working directory. Both sidebar renderers are patched — the standalone `spaces`
# mod (layouts in the 0.1.18 style) and the `sheet-side` mod (the sidebar of the stock main layout
# since 0.1.20) — with the same flow and machine guard, differing only in the anchors.
#
# Usage: install.sh [install|refresh|uninstall]
#   install    (default) clone the sidebar renderer the layout to patch references, and the layout
#              itself, through Herdr (the shown stock layout becomes my-layout), patch the renderer
#              clone's new-space button to open the OS folder picker, place the plugin's overlay mod
#              and bind cmd-n to it in keys.json (only while the chord is the stock space.new or
#              absent), show the cloned layout (idempotent; a layout referencing neither renderer
#              gets no sidebar patch and a clear report)
#   refresh    after a Herdr or plugin update: re-create the renderer clones (whichever are
#              installed) from the current stock mods and re-apply the patch — the previous clones
#              are stashed under mods-old/ (outside mods/, which Herdr scans) — and replace the
#              plugin's overlay mod with the plugin's copy. The layout clone (manual edits
#              included) and keys.json are never touched
#   uninstall  return the sidebar block of my-layout to the stock renderer, restore the cmd-n
#              binding as it was, delete mods/my-spaces, mods/my-sheet-side, mods/space-folder and
#              the agent note; a my-layout this plugin created also stops being shown (the layout it
#              was cloned from is shown again)
#   --help     show this help
# Works with HERDR_APP_HOME when set, otherwise ~/.config/herdr-app. Bash 3.2 + BSD awk/grep/sed only.

set -u

# --- Rollback state ----------------------------------------------------------------------------
# What this run has changed in the Herdr home so far. Set right BEFORE each change, so a failure in
# the middle of a change still restores a sane state. Herdr keeps working on the last working version.
CREATED_CLONES=""    # renderer clones this run created: the my-<renderer> folder names (a layout may reference both renderers, so several)
CREATED_LAYOUT=0     # this run cloned layouts/my-layout.json
STASHED_CLONES=""    # refresh: the renderer clones moved to mods-old/<name>.old-<time> ("name=path" entries)
PATCHED_CLONES=""    # renderer clones that existed before this run and whose main.js it replaced (backup: $WORK_DIR/<name>.main.js.bak)
HELPERS_BEFORE=""    # helper files of clones that existed before this run: "clone/helper=present|absent" entries (backup: $WORK_DIR/clone-helper.bak)
PATCHED_LAYOUT=0     # this run replaced layouts/my-layout.json (backup: $WORK_DIR/my-layout.json.bak)
CREATED_OVERLAY=0    # this run placed the plugin's own mod, mods/space-folder
OVERLAY_ASIDE=""     # a mods/space-folder that existed before this run replaced it (uninstall/repair)
PATCHED_KEYS=0       # this run bound cmd-n in keys.json (backup: $WORK_DIR/keys.json.bak)
REMOVED_KEYS=0       # uninstall: this run restored or removed the cmd-n binding (backup as above)
KEYS_ERROR_BEFORE="" # the two keys-error files' state before the binding was written (keys_error_signature)
KEY_STATE=""         # the cmd-n decision of this run (cmd_n_state): ours, override, taken:<action>, missing
KEYS_PREVIOUS=""     # what the chord was bound to before this run touched it (stage_keys_restore sets it on uninstall)
KEYS_LINE_WANTED=0   # this run made the binding ours: the note's cmd-n-previous line must say the truth
KEYS_LINE_VALUE=""   # what it must say: the chord's previous action, or absent
KEYS_NOTE_CHANGED=0  # this run wrote the note's cmd-n-previous line (backup: $WORK_DIR/keys-note.bak)
KEYS_NOTE_BACKUP=""  # the notes file as it was before that
NOTE_CHANGED=0       # this run appended the note to AGENTS.local.md, or uninstall removed the block
NOTE_BACKUP=""       # the notes file as it was before that ("" while NOTE_CHANGED is 1: it did not exist)
REMOVED_LAYOUT_REF=0 # uninstall: this run returned the sidebar block to the stock renderer (backup as above)
CLONE_ASIDES=""      # uninstall: the clone folders moved to mods/.name.$$.old (a list of names)
TEMP_FILE=""         # a hidden temporary file in the Herdr home on its way onto a target (replace_file)
TEMP_DIR=""          # a hidden temporary directory in the Herdr home on its way onto a target (place_overlay)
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
# needs. Each new flag joins it here, and nowhere else; the two list-shaped flags join as their
# emptiness (a renderer-clone change may concern one clone or several).
any_change() {
  [ "$((CREATED_LAYOUT + PATCHED_LAYOUT + CREATED_OVERLAY + PATCHED_KEYS + SHOWN_CHANGED + NOTE_CHANGED + KEYS_NOTE_CHANGED + REMOVED_LAYOUT_REF + REMOVED_KEYS))" -ne 0 ] && return 0
  [ -n "$CREATED_CLONES$PATCHED_CLONES" ] && return 0
  return 1
}

# list_has ITEM LIST: true when ITEM is one of the space-separated words of LIST (renderer and clone
# names never contain spaces, so the word split is safe).
list_has() {
  case " $2 " in
    *" $1 "*) return 0 ;;
  esac
  return 1
}

# rollback: best-effort restore of everything this run changed; never fails itself. The shown layout
# goes back first, so nothing on screen refers to a mod that is about to disappear.
rollback() {
  local item name state stash clone helper helper_state
  if ! any_change && [ -z "$TEMP_FILE$TEMP_DIR$HELPERS_BEFORE$CLONE_ASIDES$OVERLAY_ASIDE$STASHED_CLONES" ]; then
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
  if [ "$KEYS_NOTE_CHANGED" = 1 ]; then
    restore_file "$KEYS_NOTE_BACKUP" "$NOTES_FILE"
  fi
  if [ "$REMOVED_KEYS$PATCHED_KEYS" != "00" ]; then
    restore_file "$WORK_DIR/keys.json.bak" "$KEYS_FILE"
  fi
  if [ -n "$CLONE_ASIDES" ]; then
    for name in $CLONE_ASIDES; do
      rm -rf "$HERDR_HOME/mods/$name"
      mv "$HERDR_HOME/mods/.$name.$$.old" "$HERDR_HOME/mods/$name" \
        || echo "rollback: the $name clone is kept at $HERDR_HOME/mods/.$name.$$.old; move it back to $HERDR_HOME/mods/$name" >&2
    done
  elif [ -n "$STASHED_CLONES" ]; then
    # refresh: every stashed renderer clone back, the clones this run re-created removed first.
    for item in $STASHED_CLONES; do
      name=${item%%=*}; stash=${item#*=}
      rm -rf "$HERDR_HOME/mods/$name"
      mv "$stash" "$HERDR_HOME/mods/$name" \
        || echo "rollback: the $name clone is kept at $stash; move it back to $HERDR_HOME/mods/$name" >&2
    done
  else
    # install: a clone this run created goes away whole; a clone that existed keeps its files — the
    # helpers first, then the main.js that imports them. The clones are addressed by their folder
    # names, not through set_renderer: that points at whichever renderer ran last.
    for name in $CREATED_CLONES; do
      rm -rf "$HERDR_HOME/mods/$name"
    done
    for item in $HELPERS_BEFORE; do
      clone=${item%%/*}
      helper_state=${item#*/}
      helper=${helper_state%%=*}
      state=${helper_state#*=}
      if [ "$state" = present ]; then
        restore_file "$WORK_DIR/$clone-$helper.bak" "$HERDR_HOME/mods/$clone/$helper"
      else
        rm -f "$HERDR_HOME/mods/$clone/$helper"
      fi
    done
    for name in $PATCHED_CLONES; do
      restore_file "$WORK_DIR/$name.main.js.bak" "$HERDR_HOME/mods/$name/main.js"
    done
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
# The refresh stashes under mods-old/ are NOT deleted: they are the user's fallback until the new
# clones prove themselves.
forget_changes() {
  for name in $CLONE_ASIDES; do
    rm -rf "$HERDR_HOME/mods/.$name.$$.old" 2>/dev/null
  done
  rm -rf "$OVERLAY_ASIDE" 2>/dev/null
  CREATED_CLONES="" PATCHED_CLONES="" CREATED_LAYOUT=0 STASHED_CLONES="" HELPERS_BEFORE="" PATCHED_LAYOUT=0
  CREATED_OVERLAY=0 OVERLAY_ASIDE=""
  PATCHED_KEYS=0 REMOVED_KEYS=0
  KEYS_NOTE_CHANGED=0 KEYS_NOTE_BACKUP=""
  NOTE_CHANGED=0 NOTE_BACKUP="" REMOVED_LAYOUT_REF=0 CLONE_ASIDES="" TEMP_FILE="" TEMP_DIR="" SHOWN_CHANGED=0 SHOWN_TO=""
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

  install    (default) Clone the sidebar renderer the layout to patch references, and the layout
             itself, through Herdr, patch the renderer clone's new-space button to ask which folder
             the new space lives in (the OS folder picker; the chosen folder goes to the stock
             space.new command with every other argument default, a cancelled picker creates
             nothing, a remote focused space keeps the plain stock command), place the plugin's
             overlay mod, bind cmd-n to it in keys.json — only while the chord is the stock
             space.new or absent; a custom binding is never touched, with a warning — and show the
             layout clone. When the app shows a stock layout (Herdr 0.1.20's main, whose sidebar is
             sheet-side), it is cloned as my-layout first and the app ends on the clone; a layout
             already using the renderer is edited in place. A layout referencing neither renderer
             (terminals, win98) gets no sidebar patch and a clear report. Re-running it changes
             nothing when everything is already in place.
  refresh    After a Herdr or plugin update: re-create the renderer clones (whichever are
             installed) from the current stock mods and re-apply the patch — the previous clones
             are kept under mods-old/ (outside mods/, which Herdr scans) — and replace the
             plugin's overlay mod with the plugin's copy. The layout clone (manual edits
             included) and keys.json are never touched.
  uninstall  Return the sidebar block of my-layout to the stock renderer, restore the cmd-n
             binding as it was before the install (or its absence), delete mods/my-spaces,
             mods/my-sheet-side, mods/space-folder and the agent note. my-layout itself and
             my-files (files-drag) are left alone; a my-layout this plugin's install created stops
             being shown — the layout it was cloned from is shown again.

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

command -v herdr-app > /dev/null 2>&1 || fail "herdr-app is not on PATH: install Herdr desktop (0.1.20 or newer) or add it to PATH"
[ -d "$HERDR_HOME" ] || fail "Herdr home $HERDR_HOME does not exist (HERDR_APP_HOME): start Herdr desktop once, or point HERDR_APP_HOME at its home"

# --- What gets patched -------------------------------------------------------------------------

CLONE_LAYOUT_NAME=my-layout
CLONE_LAYOUT="$HERDR_HOME/layouts/$CLONE_LAYOUT_NAME.json"
KEYS_FILE="$HERDR_HOME/keys.json"
NOTES_FILE="$HERDR_HOME/AGENTS.local.md"
OLD_MODS_DIR="$HERDR_HOME/mods-old" # outside mods/, which Herdr scans: where refresh stashes clones

# The plugin's own files: the flow a patched renderer clone imports as ./space-folder.js (it sits in
# the plugin's mods/my-spaces folder, the folder of the first slice), and the decision module both
# that flow and the plugin's own overlay mod (mods/space-folder below) import as ./logic.js. Either
# renderer's clone gets the same two files: the "+" flow and the machine guard are shared, not forked.
PLUGIN_HELPER_DIR="$SCRIPT_DIR/mods/my-spaces"
PLUGIN_OVERLAY_DIR="$SCRIPT_DIR/mods/space-folder"
PLUGIN_FLOW="$PLUGIN_HELPER_DIR/space-folder.js"
PLUGIN_LOGIC="$PLUGIN_OVERLAY_DIR/logic.js"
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
# The plugin's own mod (not a clone): what cmd-n opens. The four files land in mods/space-folder
# together — the flow and the decision module are the very files the sidebar clone gets, so the two
# entry points cannot drift apart.
OVERLAY_MOD_NAME=space-folder
OVERLAY_DIR="$HERDR_HOME/mods/$OVERLAY_MOD_NAME"
OVERLAY_FILES="mod.json main.js logic.js space-folder.js"

# plugin_helper NAME: the plugin's file installed as NAME (in a renderer's clone and/or the overlay
# mod): the flow and the decision module both carry, the overlay's view and manifest.
plugin_helper() {
  case "$1" in
    space-folder.js) echo "$PLUGIN_FLOW" ;;
    logic.js) echo "$PLUGIN_LOGIC" ;;
    mod.json | main.js) echo "$PLUGIN_OVERLAY_DIR/$1" ;;
    *) fail "internal error: unknown helper $1" ;;
  esac
}
export NOTE_START='<!-- space-folder start -->'
export NOTE_END='<!-- space-folder end -->'
# The cmd-n binding: the chord the plugin takes over (the stock new-space hotkey), the stock command
# it replaces, and the overlay action it is bound to. cmdNKeyDecision in logic.js pins the rule.
KEYS_STOCK_ACTION=space.new
KEYS_OVERLAY_ACTION=mod.open:space-folder
KEYS_CMD_N_LINE='    "cmd-n": "mod.open:space-folder",'
# What the note remembers for uninstall, as a marked line inside the plugin's block: the chord's
# previous action, or absent.
KEYS_NOTE_PREVIOUS_PREFIX='<!-- space-folder keys: cmd-n-previous: '

# Scratch space for Herdr output, patched files and backups: outside the Herdr home, which Herdr watches.
WORK_DIR=$(mktemp -d "${TMPDIR:-/tmp}/herdr-space-folder.XXXXXX") || fail "cannot create a temporary directory"
trap '[ "$KEEP_WORK_DIR" = 1 ] || rm -rf "$WORK_DIR"' EXIT
# An interrupt (Ctrl-C, SIGTERM, a closed terminal) rolls back like a failure: Herdr keeps the last working version.
trap 'fail "interrupted, rolling back"' INT TERM HUP

# The plugin folder must be whole: its files are what gets installed.
for f in $CLONE_HELPERS $OVERLAY_FILES; do
  [ -f "$(plugin_helper "$f")" ] || fail "the plugin's file $(plugin_helper "$f") is missing: the plugin folder is incomplete, re-install it"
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
  [ "$HERDR_RC" -eq 0 ] || fail "Herdr's check of $1 failed (herdr-app check exited $HERDR_RC): $(oneline "$WORK_DIR/out") $(oneline "$WORK_DIR/err"). To rebuild it from the current stock mod and this plugin: bash \"$SCRIPT_DIR/install.sh\" refresh"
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

# recorded_clone_name FILE: the layout a layout clone was made from (cloned_from.name), read the same
# way (the first "name" after the first "cloned_from"). The re-clone hint uses it, so the instruction
# names the layout Herdr itself recorded — not a hard-coded one (a clone may come from any stock
# layout, either sidebar style).
recorded_clone_name() {
  awk '
    {
      if (!seen) {
        i = index($0, "\"cloned_from\"")
        if (!i) next
        seen = 1
        rest = substr($0, i)
      } else rest = $0
      j = index(rest, "\"name\"")
      if (!j) next
      rest = substr(rest, j + length("\"name\""))
      sub(/^[^:]*:/, "", rest)
      sub(/[ \t]*[},].*$/, "", rest)
      gsub(/[ \t"]/, "", rest)
      print rest
      exit
    }' "$1" 2>/dev/null
}

# version_check: the layout clone was made from the stock layout of some Herdr version. Herdr never
# updates clones, so after an update the clone may lack what the stock layout gained: say how to
# re-clone it. Nothing is re-cloned here (manual layout edits must survive). The instruction names
# the source layout Herdr itself recorded in the clone — any stock layout, either sidebar style.
version_check() {
  local recorded current source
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
  source=$(recorded_clone_name "$CLONE_LAYOUT")
  [ -n "$source" ] || source=main # the stock layout, either sidebar style, when the record does not say
  cat <<EOF
note: Herdr $current is running, but $CLONE_LAYOUT was cloned from Herdr $recorded's $source.
      The stock layout may have changed since. To re-clone it (manual edits of my-layout are not
      kept; copy them over afterwards):
        herdr-app do layout.switch '{"name":"$source"}'
        mv "$CLONE_LAYOUT" "$CLONE_LAYOUT.old-\$(date +%Y%m%d-%H%M%S)"
        bash "$SCRIPT_DIR/install.sh" install
      (install clones $source as my-layout again, re-applies this plugin's spaces-block edit —
        whichever of the two sidebar renderers that layout references — and shows it; the edits of
        files-drag and branch-switch, if they are installed, need their own install afterwards.
        Or, by hand: herdr-app do layout.clone '{"name":"$source","as":"my-layout"}' once the old
        clone is gone, then re-run install.)
EOF
}

# clone_version_check: the renderer clones were made from the stock mod of some Herdr version —
# refresh is what re-creates them, so their staleness says so. Advice only, like the layout check:
# nothing is re-cloned behind the user's back. Refresh itself does not run this (it just re-created
# the clones at the running version); install does, where a stale clone otherwise hides behind
# "already installed". The clone folders are addressed by their my-<renderer> names directly, not
# through set_renderer: that would re-point this run's rollback state at the last renderer checked.
clone_version_check() {
  local r recorded current mod_json
  run_herdr --version
  current=$(head -n 1 "$WORK_DIR/out")
  if [ "$HERDR_RC" -ne 0 ] || [ -z "$current" ]; then
    echo "note: Herdr's version is unavailable (herdr-app --version exited $HERDR_RC), the renderer clone version check is skipped"
    return 0
  fi
  current=${current#herdr-app }
  for r in spaces sheet-side; do
    mod_json="$HERDR_HOME/mods/my-$r/mod.json"
    [ -f "$mod_json" ] || continue
    recorded=$(recorded_version "$mod_json")
    [ -n "$recorded" ] || continue
    if [ "$recorded" != "$current" ]; then
      cat <<EOF
note: Herdr $current is running, but mods/my-$r was cloned from Herdr $recorded's $r.
      The stock mod may have changed since. To re-create the clone from the current stock mod (the
      previous clone is kept under mods-old/):
        bash "$SCRIPT_DIR/install.sh" refresh
EOF
    fi
  done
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

# compute_patched_clone SRC: the edit of SRC (a stock renderer main.js) in $WORK_DIR/<clone>.main.js
# (one work file per clone, so a layout referencing both renderers stages both), verified. On Herdr
# 0.1.20 the result is known byte for byte; a later stock mod gets the same edits.
compute_patched_clone() {
  require_mod_anchors "$1"
  patch_mod "$1" "$WORK_DIR/$CLONE_MOD_NAME.main.js" || fail "could not compute the patched $STOCK_MOD_NAME clone"
  [ "$(count_whole_lines "$MOD_ANCHOR_PLUS" "$WORK_DIR/$CLONE_MOD_NAME.main.js")" -eq 0 ] || fail "internal error: the stock click handler is still in the patched clone, nothing was written"
  [ "$(count_whole_lines "$MOD_REPLACEMENT_PLUS" "$WORK_DIR/$CLONE_MOD_NAME.main.js")" -eq 1 ] || fail "internal error: the patched click handler is not unique in the patched clone, nothing was written"
  [ "$(count_whole_lines "$MOD_INSERT_IMPORT" "$WORK_DIR/$CLONE_MOD_NAME.main.js")" -eq 1 ] || fail "internal error: the flow import is not unique in the patched clone, nothing was written"
  [ "$(count_whole_lines "$MOD_ANCHOR_IMPORT" "$WORK_DIR/$CLONE_MOD_NAME.main.js")" -eq 1 ] || fail "internal error: the stock herdr import is not unique in the patched clone, nothing was written"
  if ! cmp -s "$WORK_DIR/$CLONE_MOD_NAME.main.js" "$REFERENCE_CLONE_JS"; then
    echo "note: the stock $STOCK_MOD_NAME mod is not Herdr 0.1.20's; the edit was applied to the current one"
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

# layout_renderers FILE: which sidebar renderers a layout references — "spaces" and/or "sheet-side",
# in that fixed order (install walks the renderers in it, so the work of a both-renderer layout is
# deterministic), nothing when neither. A reference counts when it is one this plugin would edit: a
# layout already pointing at one of the plugin's clones counts (that is this plugin's own edit, from
# an earlier install). A sheet-side reference whose spaces-part sequence is absent counts as
# "sheet-side" anyway: the anchor validation stops the run fail closed. A layout with no reference
# at all is the "neither" case — no sidebar patch. A layout referencing both renderers (a hand-built
# mix of the two sidebar eras) yields both: install patches every renderer the layout references,
# each with its own clone.
layout_renderers() {
  local f="$1" found=""
  if [ "$(count_lines_with "$SPACES_LAYOUT_TO" "$f")" -gt 0 ] || [ "$(count_lines_with "$SPACES_LAYOUT_FROM" "$f")" -gt 0 ]; then
    found="spaces"
  fi
  if [ "$(count_sequence "$SHEET_SEQ_REPL" "$SHEET_SEQ_PROPS" "$SHEET_SEQ_PART" "$f")" -gt 0 ] \
     || [ "$(count_sequence "$SHEET_SEQ_MOD" "$SHEET_SEQ_PROPS" "$SHEET_SEQ_PART" "$f")" -gt 0 ] \
     || [ "$(count_lines_with "$SHEET_REF" "$f")" -gt 0 ]; then
    found="$found sheet-side"
  fi
  printf '%s\n' "${found# }"
}

# --- keys.json ---------------------------------------------------------------------------------
# keys.json is pretty-printed JSON with sections ("global", "terminal", ...), one binding per line,
# written by Herdr. This plugin binds cmd-n to its overlay mod — a deliberate, documented deviation
# from branch-switch's "only write free chords" rule: cmd-n is THE new-space hotkey, and it must
# behave like the patched "+". The binding is written only while the chord is absent or bound to
# exactly the stock command (cmdNKeyDecision in logic.js pins the same rule); a custom binding is
# never touched, and what was there is remembered so uninstall restores it exactly. Herdr reads the
# file live: a file it refuses keeps the last good version working, and the reason lands next to the
# file — keys.error on 0.1.20, keys.json.error on 0.1.18-era builds — both names are watched, and a
# refusal rolls the whole run back. Every edit is line-based, computed in $WORK_DIR first, and
# reproduces the file byte for byte apart from the lines it changes.

# count_chars FILE CHAR: how many times CHAR occurs in FILE.
count_chars() { tr -dc "$2" < "$1" 2>/dev/null | wc -c | tr -d ' '; }

# line_count FILE: the number of lines of FILE (its newlines; a last line without one still counts
# as a line for awk, which is why the keys edits compare newline counts on both sides).
line_count() { wc -l < "$1" | tr -d ' '; }

# keys_cmd_n_count FILE: the number of lines that bind the chord (every section counts: a binding in
# a more specific one shadows the global).
keys_cmd_n_count() {
  local n
  n=$(grep -cE '^[[:space:]]*"cmd-n"[[:space:]]*:' "$1" 2>/dev/null) || n=0
  printf '%s\n' "${n:-0}"
}

# keys_cmd_n_action FILE: the action of the chord's first binding line, as written: the string form
# without its quotes ("space.new", "mod.open:picker"), the object form as its text. Nothing when the
# chord is absent. The staging and the messages read this one line; the decision reads them all
# (keys_cmd_n_actions).
keys_cmd_n_action() {
  grep -E '^[[:space:]]*"cmd-n"[[:space:]]*:' "$1" 2>/dev/null | head -n 1 \
    | sed -E 's/^[^:]*:[[:space:]]*//; s/[[:space:]]*,[[:space:]]*$//; s/^"(.*)"$/\1/'
}

# keys_cmd_n_actions FILE: the action of every line that binds the chord, one per output line, in
# file order — every section counts (a binding in a more specific one shadows the global), which is
# what the decision needs: the first line alone never tells the whole truth.
keys_cmd_n_actions() {
  grep -E '^[[:space:]]*"cmd-n"[[:space:]]*:' "$1" 2>/dev/null \
    | sed -E 's/^[^:]*:[[:space:]]*//; s/[[:space:]]*,[[:space:]]*$//; s/^"(.*)"$/\1/'
}

# cmd_n_state: set KEY_STATE and KEYS_PREVIOUS for install, mirroring cmdNKeyDecision of logic.js
# over every binding of the chord (a more specific section's binding shadows the global one, so the
# first line alone never tells the whole truth): "ours" (the chord's every binding already opens
# this plugin's overlay: nothing to do), "override" (the chord is provably free — no binding at
# all, or exactly one and it is the stock command: write the binding — KEYS_PREVIOUS says what
# uninstall restores, absent or the stock action), "taken:<action>" (one binding, a person's:
# left alone, with a warning), "taken-several:<actions>" (several bindings, whatever they are —
# a hand arrangement: left alone, with a warning) or "missing" (no keys.json: skipped with a
# message). Requires keys.json to exist for the first four.
cmd_n_state() {
  local actions count joined
  if [ ! -f "$KEYS_FILE" ]; then KEY_STATE=missing; return 0; fi
  actions=$(keys_cmd_n_actions "$KEYS_FILE")
  count=$(printf '%s\n' "$actions" | grep -c .)
  if [ "$count" -eq 0 ]; then
    KEY_STATE=override; KEYS_PREVIOUS=absent
  elif [ "$count" -eq 1 ]; then
    case "$actions" in
      "$KEYS_STOCK_ACTION") KEY_STATE=override; KEYS_PREVIOUS="$KEYS_STOCK_ACTION" ;;
      "$KEYS_OVERLAY_ACTION") KEY_STATE=ours ;;
      *) KEY_STATE="taken:$actions" ;;
    esac
  elif ! printf '%s\n' "$actions" | grep -qvxF "$KEYS_OVERLAY_ACTION"; then
    KEY_STATE=ours # every binding of the chord is this plugin's: nothing to do
  else
    joined=$(printf '%s\n' "$actions" | awk 'NR > 1 { printf ", " }; { printf "%s", $0 }')
    KEY_STATE="taken-several:$joined"
  fi
}

# keys_global_open FILE: the "global" section's opening line as "<line> multi" (the entries follow on
# their own lines, possibly none) or "<line> empty" ("global": {} on one line); nothing when the file
# has no such line, or more than one, or one with entries on the same line (then the binding is
# skipped). From branch-switch, which binds its free chord the same way.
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

# patch_keys_cmd_n SRC DST FROM TO: DST is SRC with the chord's standalone binding line's value FROM
# (the string form) replaced by TO — the line keeps its place, indentation and trailing comma, and
# every other byte is reproduced exactly. Install swaps the stock command for the overlay action;
# uninstall swaps it back.
patch_keys_cmd_n() {
  KEYS_VALUE_FROM="$3" KEYS_VALUE_TO="$4" awk '
    function out(s) { if (n++) printf "\n"; printf "%s", s }
    /^[ \t]*"cmd-n"[ \t]*:/ {
      line = $0
      match(line, /^[ \t]*/)
      indent = substr(line, 1, RLENGTH)
      value = substr(line, RLENGTH + 1)
      sub(/^"cmd-n"[ \t]*:[ \t]*/, "", value)
      comma = ""
      if (value ~ /,[ \t]*$/) { comma = ","; sub(/[ \t]*,$/, "", value) }
      if (value == "\"" ENVIRON["KEYS_VALUE_FROM"] "\"") {
        out(indent "\"cmd-n\": \"" ENVIRON["KEYS_VALUE_TO"] "\"" comma)
        next
      }
    }
    { out($0) }' "$1" > "$2"
}

# patch_keys_add SRC DST OPEN FORM: DST is SRC with the chord's binding appended as the last entry of
# the "global" section that opens on line OPEN (FORM multi: the entries follow on their own lines;
# FORM empty: "global": {} on one line). Comma-safe: the previous last entry gets its comma, an empty
# object is opened up. From branch-switch, which appends its free chord the same way.
patch_keys_add() {
  KEYS_OPEN_LINE="$3" KEYS_FORM="$4" KEYS_ENTRY="\"cmd-n\": \"$KEYS_OVERLAY_ACTION\"" awk '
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

# patch_keys_remove SRC DST: DST is SRC without every line whose value is the overlay action (the
# chord may differ: a person may have bound another one), comma-safe: when the removed line was the
# last entry of its section, the new last entry loses the comma it no longer needs. Uninstall undoes
# the bindings with it. From branch-switch, which removes its own the same way.
patch_keys_remove() {
  awk '
    function out(s) { if (n++) printf "\n"; printf "%s", s }
    $0 ~ /^[ \t]*"[^"]*"[ \t]*:[ \t]*"mod\.open:space-folder"[ \t]*,?[ \t]*$/ {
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

# count_ours_bindings FILE: the number of lines whose value is the overlay action (the string form,
# the only form this plugin writes; a hand-written object form is left for a person, as it would not
# dangle silently the way an unresolvable mod.open does).
count_ours_bindings() {
  local n
  n=$(grep -cE '^[[:space:]]*"[^"]*"[[:space:]]*:[[:space:]]*"mod\.open:space-folder"[[:space:]]*,?[[:space:]]*$' "$1" 2>/dev/null) || n=0
  printf '%s\n' "${n:-0}"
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

# stage_keys: compute the keys.json with the chord bound to the overlay in $WORK_DIR/keys.json and
# verify it. Only called with KEY_STATE=override. Returns 1, saying why, when keys.json is not in the
# shape this script edits (the binding is skipped then, the rest of the install goes on).
stage_keys() {
  local open form lines
  if [ "$(keys_cmd_n_count "$KEYS_FILE")" -eq 1 ]; then
    # The stock command, on a line of its own: its value is swapped in place (mid-section is fine).
    patch_keys_cmd_n "$KEYS_FILE" "$WORK_DIR/keys.json" "$KEYS_STOCK_ACTION" "$KEYS_OVERLAY_ACTION" || fail "could not compute the keys.json with cmd-n"
    if [ "$(keys_cmd_n_action "$WORK_DIR/keys.json")" != "$KEYS_OVERLAY_ACTION" ]; then
      echo "the cmd-n line of $KEYS_FILE is not a binding on a line of its own, so it cannot be edited in place: the binding is skipped. Add \"cmd-n\": \"$KEYS_OVERLAY_ACTION\" to keys.json yourself"
      return 1
    fi
    lines=0
  else
    # The chord is absent: the binding is appended as the last entry of "global".
    open=$(keys_global_open "$KEYS_FILE")
    if [ -z "$open" ]; then
      echo "cannot find the \"global\" section of $KEYS_FILE as Herdr writes it: the binding is skipped. Add \"cmd-n\": \"$KEYS_OVERLAY_ACTION\" to it yourself"
      return 1
    fi
    form=${open#* }
    case "$form" in multi) lines=1 ;; empty) lines=2 ;; esac
    patch_keys_add "$KEYS_FILE" "$WORK_DIR/keys.json" "${open%% *}" "$form" || fail "could not compute the keys.json with cmd-n"
  fi
  same_ending "$KEYS_FILE" "$WORK_DIR/keys.json"
  [ "$(count_lines_with "\"$KEYS_OVERLAY_ACTION\"" "$WORK_DIR/keys.json")" -eq 1 ] || fail "internal error: the cmd-n binding is not in the computed keys.json exactly once, nothing was written"
  verify_keys_shape "$KEYS_FILE" "$WORK_DIR/keys.json" "$lines"
  return 0
}

# stage_keys_restore: the opposite, for uninstall: the chord's binding goes back to what the note
# says it was before the install (absent, or the stock action — or unknown, when the note lost the
# line: then the stock action, the only other value the override rule allows), and every other chord
# bound to this plugin's overlay is removed (it would dangle once the mod is deleted). Sets
# KEYS_PREVIOUS for the messages: absent, the stock action, fallback (the note did not say), or
# foreign (the chord is bound to something else: left alone).
stage_keys_restore() {
  local previous swapped lines
  cp "$KEYS_FILE" "$WORK_DIR/keys-stage" || fail "could not read $KEYS_FILE"
  previous=$(keys_note_previous)
  swapped=0
  if [ "$(keys_cmd_n_action "$WORK_DIR/keys-stage")" = "$KEYS_OVERLAY_ACTION" ]; then
    if [ "$previous" = absent ]; then
      patch_keys_remove "$WORK_DIR/keys-stage" "$WORK_DIR/keys.json" || fail "could not compute the keys.json without the cmd-n binding"
      KEYS_PREVIOUS=absent
    else
      patch_keys_cmd_n "$WORK_DIR/keys-stage" "$WORK_DIR/keys.json" "$KEYS_OVERLAY_ACTION" "$KEYS_STOCK_ACTION" || fail "could not compute the keys.json with cmd-n restored"
      if [ "$previous" = "$KEYS_STOCK_ACTION" ]; then KEYS_PREVIOUS="$KEYS_STOCK_ACTION"; else KEYS_PREVIOUS=fallback; fi
      swapped=1
    fi
  else
    cp "$WORK_DIR/keys-stage" "$WORK_DIR/keys.json" || fail "could not read the computed keys.json"
    KEYS_PREVIOUS=foreign
  fi
  # Chords still bound to the overlay go too (a no-op after the absent branch, which removed them).
  if [ "$swapped" = 1 ] || [ "$KEYS_PREVIOUS" = foreign ]; then
    patch_keys_remove "$WORK_DIR/keys.json" "$WORK_DIR/keys-stage2" || fail "could not compute the keys.json without this plugin's bindings"
    mv "$WORK_DIR/keys-stage2" "$WORK_DIR/keys.json" || fail "could not compute the keys.json without this plugin's bindings"
  fi
  same_ending "$KEYS_FILE" "$WORK_DIR/keys.json"
  [ "$(count_lines_with "\"$KEYS_OVERLAY_ACTION\"" "$WORK_DIR/keys.json")" -eq 0 ] || fail "internal error: a binding to this plugin's overlay is still in the computed keys.json, nothing was written"
  lines=$((0 - $(count_ours_bindings "$KEYS_FILE") + swapped))
  verify_keys_shape "$KEYS_FILE" "$WORK_DIR/keys.json" "$lines"
  return 0
}

# keys_cmd_n_taken_message: what to tell when cmd-n is bound, but not to this plugin's overlay (a
# hand rewrite: it stays). From branch-switch, which says the same about its own chord.
keys_cmd_n_taken_message() {
  local action
  [ -f "$KEYS_FILE" ] || return 0
  action=$(keys_cmd_n_action "$KEYS_FILE")
  [ -n "$action" ] && [ "$action" != "$KEYS_OVERLAY_ACTION" ] || return 0
  echo "cmd-n is bound to $action, not to this plugin: left alone"
}

# keys_error_signature: the state of the two error files Herdr writes next to keys.json when it
# refuses it (keys.error on 0.1.20, keys.json.error on 0.1.18-era builds), so a refusal after the
# write is told from an error that was already there.
keys_error_signature() {
  local f name sig=""
  for f in "$HERDR_HOME/keys.error" "$HERDR_HOME/keys.json.error"; do
    name=${f##*/}
    if [ -e "$f" ]; then
      sig="$sig $name=$(cksum < "$f" 2>/dev/null) "
    else
      sig="$sig $name=absent "
    fi
  done
  printf '%s' "$sig"
}

# keys_rejected: after the binding was written, Herdr (which reads keys.json live) had its chance to
# refuse the file: an error file that appeared, changed, or was rewritten since then says it did.
keys_rejected() {
  local f name now
  sleep 1
  for f in "$HERDR_HOME/keys.error" "$HERDR_HOME/keys.json.error"; do
    [ -e "$f" ] || continue
    name=${f##*/}
    now=$(cksum < "$f" 2>/dev/null)
    case "$KEYS_ERROR_BEFORE" in
      *" $name=absent "*) return 0 ;;
      *" $name=$now "*) ;;
      *) return 0 ;;
    esac
    [ "$f" -nt "$WORK_DIR/keys-before" ] && return 0
  done
  return 1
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
# is there (a clone that existed before this run; a fresh one is covered by CREATED_CLONES — and per
# clone, so one fresh clone does not silence the backup of another) and stage the plugin's file in
# $WORK_DIR (one work file per clone: $WORK_DIR/<clone>-<helper>).
stage_helpers() {
  local helper
  for helper in $CLONE_HELPERS; do
    cmp -s "$CLONE_DIR/$helper" "$(plugin_helper "$helper")" && continue
    if ! list_has "$CLONE_MOD_NAME" "$CREATED_CLONES"; then
      if [ -f "$CLONE_DIR/$helper" ]; then
        cp "$CLONE_DIR/$helper" "$WORK_DIR/$CLONE_MOD_NAME-$helper.bak" || fail "could not back up $CLONE_DIR/$helper"
        HELPERS_BEFORE="$HELPERS_BEFORE$CLONE_MOD_NAME/$helper=present "
      else
        HELPERS_BEFORE="$HELPERS_BEFORE$CLONE_MOD_NAME/$helper=absent "
      fi
    fi
    cp "$(plugin_helper "$helper")" "$WORK_DIR/$CLONE_MOD_NAME-$helper" || fail "could not stage $helper"
  done
}

# write_helpers: put the staged helper files into the clone, each through its own hidden temporary file.
# Called after set_renderer, so it writes this renderer's staged files only.
write_helpers() {
  local helper
  for helper in $CLONE_HELPERS; do
    [ -f "$WORK_DIR/$CLONE_MOD_NAME-$helper" ] || continue
    replace_file "$WORK_DIR/$CLONE_MOD_NAME-$helper" "$CLONE_DIR/$helper" || fail "could not write $CLONE_DIR/$helper"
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
- `mods/space-folder` is this plugin's own mod (not a clone): the overlay `mod.open` opens, it runs
  the very same `newSpace()` flow and closes itself. It carries the same `space-folder.js` and
  `logic.js` the sidebar clone has, so the two entry points cannot drift.
- `keys.json` binds `cmd-n` to `mod.open:space-folder`, so the hotkey opens the same dialog as the
  "+". The installer overrides `cmd-n` only while it is the stock `space.new` or absent — never a
  person's custom binding — and remembers what it was in the marked `cmd-n-previous` line at the top
  of this block; uninstall restores it exactly. To restore the stock binding by hand: put
  `"cmd-n": "space.new"` back (or remove the line) in the `global` section.
- `layouts/my-layout.json` has its spaces block pointed at the clone (the standalone block's
  `"mod": "my-spaces"`, or the sheet sidebar's spaces part's `"mod": "my-sheet-side"` — a layout
  referencing both renderers gets both edits). The layout is shared with files-drag and
  branch-switch, whose blocks this plugin leaves alone.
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
- Refresh, after a Herdr or plugin update (re-creates the renderer clones from the current stock
  mods and re-applies the patch, replaces `mods/space-folder` with the plugin's copy; the layout
  clone and `keys.json` are not touched): `bash "@@SCRIPT_DIR@@/install.sh" refresh`, or
  `herdr plugin action invoke space-folder.refresh`. The clones it replaces are kept under
  `<home Herdr>/mods-old/my-spaces.old-<time>` and `my-sheet-side.old-<time>` (outside `mods/`):
  delete them once the new ones work.
- Uninstall (returns the spaces block to the stock renderer, restores the cmd-n binding, deletes
  `mods/my-spaces`, `mods/my-sheet-side`, `mods/space-folder` and this block; `my-layout` and the
  other plugins' blocks stay — and when this plugin's install created my-layout, the layout Herdr
  shows goes back to the layout it was cloned from):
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

# keys_note_previous: what the note says the chord was bound to before this plugin overrode it (the
# marked line write_keys_note_line keeps): an action string, absent, or nothing when the note does
# not say — an older install, or a note re-created by hand.
keys_note_previous() {
  [ -f "$NOTES_FILE" ] || return 0
  sed -n 's/^<!-- space-folder keys: cmd-n-previous: \(.*\) -->$/\1/p' "$NOTES_FILE" 2>/dev/null | head -n 1
}

# write_keys_note_line: record what the chord was bound to before this plugin overrode it — "absent"
# or the action string — as a marked line inside the plugin's note block, right after the start
# marker, so uninstall restores the previous state exactly. Only called when this run made the
# binding ours; an existing line is replaced, never duplicated. Like the note itself, a line that
# cannot be written does not undo the install.
write_keys_note_line() {
  [ "$KEYS_LINE_WANTED" = 1 ] || return 0
  [ -f "$NOTES_FILE" ] && grep -qF "$NOTE_START" "$NOTES_FILE" || return 0
  cp "$NOTES_FILE" "$WORK_DIR/keys-note.bak" || keys_note_failed
  KEYS_NOTE_BACKUP="$WORK_DIR/keys-note.bak"
  KEYS_NOTE_VALUE="$KEYS_LINE_VALUE" awk '
    function out(s) { if (n++) printf "\n"; printf "%s", s }
    $0 == ENVIRON["NOTE_START"] {
      out($0)
      out("<!-- space-folder keys: cmd-n-previous: " ENVIRON["KEYS_NOTE_VALUE"] " -->")
      next
    }
    /^<!-- space-folder keys: cmd-n-previous: / { next }
    { out($0) }' "$NOTES_FILE" > "$WORK_DIR/keys-note" || keys_note_failed
  same_ending "$NOTES_FILE" "$WORK_DIR/keys-note"
  KEYS_NOTE_CHANGED=1
  replace_file "$WORK_DIR/keys-note" "$NOTES_FILE" || keys_note_failed
  KEYS_NOTE_CHANGED=0 KEYS_NOTE_BACKUP=""
}

# keys_note_failed: the cmd-n-previous line could not be recorded. Like a failed note, this does not
# undo the install (Herdr verified it); the notes file is put back as it was, and the run fails —
# uninstall then falls back to restoring the application default.
keys_note_failed() {
  if [ -z "$KEYS_NOTE_BACKUP" ]; then
    rm -f "$NOTES_FILE"
  else
    restore_file "$KEYS_NOTE_BACKUP" "$NOTES_FILE"
  fi
  KEYS_NOTE_CHANGED=0 KEYS_NOTE_BACKUP=""
  printf 'install.sh: error: could not record the cmd-n binding in %s\n' "$NOTES_FILE" >&2
  exit 1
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
# work (the changes are forgotten), then the agent note is written, and the cmd-n-previous line in
# it when this run made the binding ours.
finish_run() {
  forget_changes
  write_note
  write_keys_note_line
}

# --- install -----------------------------------------------------------------------------------

# report_no_sidebar SOURCE_LAYOUT: the "neither renderer" case — the layout that would be patched
# references no spaces sidebar at all, so there is no new-space button to patch. Said clearly; the
# run still succeeds and still installs everything else it has: the cmd-n flow (issue #9).
report_no_sidebar() {
  local inspected
  if [ -n "$1" ]; then
    inspected="the layout Herdr shows ($1, $HERDR_HOME/layouts/$1.json)"
  else
    inspected="$CLONE_LAYOUT (the layout this plugin patches)"
  fi
  echo "the sidebar \"+\" was not patched: $inspected references neither sidebar renderer this"
  echo "plugin patches (the standalone spaces mod, or the sheet-side sidebar of the stock main"
  echo "layout), so there is no new-space button to take the folder question. The cmd-n flow is"
  echo "installed regardless."
}

install_space_folder() {
  local need_js="" need_helpers="" need_layout="" need_overlay=0 need_keys=0 did_work=0 source_layout="" renderers="" r did_sidebar_work=0 clone_list="" src="" step=0

  # The layout to patch is my-layout, the clone the repo's plugins share (files-drag and
  # branch-switch may own it too). When it is missing, the layout Herdr shows decides whether there
  # is a sidebar to patch at all — and which renderer my-layout is cloned from: a stock shown layout
  # (Herdr 0.1.20's main, whose sidebar is sheet-side) is cloned first and the clone is what gets
  # patched; a layout already using the renderer (my-layout there, as files-drag leaves it) is
  # re-pointed in place. A layout may reference BOTH renderers (a hand-built mix of the two sidebar
  # eras): every renderer it references is patched, each with its own clone and its own layout edit.
  # With no renderer at all there is no sidebar part — only the cmd-n flow below installs.
  if [ -f "$CLONE_LAYOUT" ]; then
    renderers=$(layout_renderers "$CLONE_LAYOUT")
  else
    pre_flight
    source_layout=$SHOWN_BEFORE
    [ -f "$HERDR_HOME/layouts/$source_layout.json" ] \
      || fail "the layout Herdr shows ($source_layout) has no file in $HERDR_HOME/layouts: cannot clone it as $CLONE_LAYOUT_NAME"
    renderers=$(layout_renderers "$HERDR_HOME/layouts/$source_layout.json")
  fi
  if [ -z "$renderers" ]; then
    report_no_sidebar "$source_layout"
  else
    # What is in place, by the files this plugin owns (never by a folder's listing: Herdr adds
    # files) — per renderer, in the fixed order layout_renderers found them in.
    for r in $renderers; do
      set_renderer "$r"
      if [ -d "$CLONE_DIR" ]; then
        [ -f "$CLONE_JS" ] || fail "$CLONE_JS is missing: mods/$CLONE_MOD_NAME is not a working clone. Remove the folder and re-run install, or run 'install.sh refresh' to re-create it from the current stock mod"
        [ "$(clone_js_state "$CLONE_JS")" != other ] || fail "$CLONE_JS is neither the stock mod nor this plugin's edit: run 'install.sh refresh' to re-create the clone from the current stock mod, or remove the mods/$CLONE_MOD_NAME folder and re-run install (nothing was written)"
      fi
      clone_js_needs_patch && need_js="$need_js $r"
      helpers_needed && need_helpers="$need_helpers $r"
      layout_patched || need_layout="$need_layout $r"
    done
  fi
  overlay_ok || need_overlay=1
  # The cmd-n decision (cmd_n_state mirrors cmdNKeyDecision of logic.js): override, ours, taken or
  # missing — the binding is written only on override.
  cmd_n_state
  [ "$KEY_STATE" = override ] && need_keys=1
  [ -z "$need_js$need_helpers$need_layout" ] && [ "$need_overlay$need_keys" = "00" ] || did_work=1
  [ -z "$need_js$need_helpers$need_layout" ] || did_sidebar_work=1

  if [ "$did_work" = 0 ]; then
    # Everything is in place: change nothing, switch nothing.
    if [ -z "$renderers" ]; then
      echo "already installed: mods/$OVERLAY_MOD_NAME is in place, nothing to do"
    else
      for r in $renderers; do
        set_renderer "$r"
        clone_list="$clone_list mods/$CLONE_MOD_NAME,"
      done
      echo "already installed:${clone_list} mods/$OVERLAY_MOD_NAME and layouts/$CLONE_LAYOUT_NAME.json are in place, nothing to do"
    fi
  else
    ensure_pre_flight
    # Validate the anchors before creating anything, per renderer: on the stock renderer mod, and on
    # the layout the edit anchors on — the shown stock layout when my-layout is still to be cloned
    # from it, else the clone itself.
    for r in $renderers; do
      set_renderer "$r"
      if list_has "$r" "$need_js"; then require_mod_anchors "$STOCK_MOD_JS"; fi
      if list_has "$r" "$need_layout"; then
        if [ -n "$source_layout" ]; then
          require_layout_anchors "$HERDR_HOME/layouts/$source_layout.json"
        else
          require_layout_anchors "$CLONE_LAYOUT"
        fi
      fi
    done

    # The renderer clones first (the layout edit anchors on the created clone, so it must exist
    # before anything else), then the layout clone.
    for r in $renderers; do
      set_renderer "$r"
      if [ ! -d "$CLONE_DIR" ]; then
        CREATED_CLONES="$CREATED_CLONES $CLONE_MOD_NAME"
        herdr_clone mod "$STOCK_MOD_NAME" "$CLONE_MOD_NAME"
      fi
    done
    if [ -n "$renderers" ] && [ -n "$source_layout" ]; then
      CREATED_LAYOUT=1
      LAYOUT_CREATED_FROM=$source_layout
      SHOWN_CHANGED=1 SHOWN_TO=$CLONE_LAYOUT_NAME # layout.clone shows the clone
      herdr_clone layout "$source_layout" "$CLONE_LAYOUT_NAME"
    fi
    for r in $renderers; do
      set_renderer "$r"
      [ -f "$CLONE_JS" ] || fail "Herdr did not create $CLONE_JS"
    done
    [ -z "$renderers" ] || [ -f "$CLONE_LAYOUT" ] || fail "Herdr did not create $CLONE_LAYOUT"

    # Compute every edit outside the Herdr home and validate it before anything is replaced: each
    # renderer's clone edit and helpers under its clone's own name, the layout edits chained through
    # work files — only the renderers whose reference needs patching, one write from one backup (the
    # reverse of uninstall's revert chain).
    for r in $renderers; do
      set_renderer "$r"
      if list_has "$r" "$need_js"; then
        compute_patched_clone "$CLONE_JS"
        list_has "$CLONE_MOD_NAME" "$CREATED_CLONES" \
          || cp "$CLONE_JS" "$WORK_DIR/$CLONE_MOD_NAME.main.js.bak" || fail "could not back up $CLONE_JS"
      fi
      if list_has "$r" "$need_helpers"; then stage_helpers; fi
    done
    if [ -n "$need_layout" ]; then
      src="$CLONE_LAYOUT"
      for r in $renderers; do
        set_renderer "$r"
        list_has "$r" "$need_layout" || continue
        step=$((step + 1))
        compute_patched_layout "$src" "$WORK_DIR/my-layout.$step"
        src="$WORK_DIR/my-layout.$step"
      done
      cp "$WORK_DIR/my-layout.$step" "$WORK_DIR/my-layout.json" || fail "could not stage the patched layout"
      [ "$CREATED_LAYOUT" = 1 ] || cp "$CLONE_LAYOUT" "$WORK_DIR/my-layout.json.bak" || fail "could not back up $CLONE_LAYOUT"
    fi
    if [ "$need_overlay" = 1 ]; then stage_overlay; fi
    if [ "$need_keys" = 1 ]; then
      if stage_keys; then
        cp "$KEYS_FILE" "$WORK_DIR/keys.json.bak" || fail "could not back up $KEYS_FILE"
      else
        need_keys=0 # keys.json is not in the shape this script edits: skipped, said above
      fi
    fi

    # Write atomically, per clone: its helpers go in before its main.js, which imports them (a load
    # whose relative import is missing fails; Herdr keeps the previous version and lists the error).
    for r in $renderers; do
      set_renderer "$r"
      write_helpers
      if list_has "$r" "$need_js"; then
        list_has "$CLONE_MOD_NAME" "$CREATED_CLONES" || PATCHED_CLONES="$PATCHED_CLONES $CLONE_MOD_NAME"
        replace_file "$WORK_DIR/$CLONE_MOD_NAME.main.js" "$CLONE_JS" || fail "could not write $CLONE_JS"
      fi
    done
    if [ "$need_overlay" = 1 ]; then place_overlay; fi
    if [ -n "$need_layout" ]; then
      PATCHED_LAYOUT=1
      replace_file "$WORK_DIR/my-layout.json" "$CLONE_LAYOUT" || fail "could not write $CLONE_LAYOUT"
    fi
    if [ "$need_keys" = 1 ]; then
      KEYS_ERROR_BEFORE=$(keys_error_signature)
      touch "$WORK_DIR/keys-before"
      PATCHED_KEYS=1
      KEYS_LINE_WANTED=1 KEYS_LINE_VALUE="$KEYS_PREVIOUS"
      replace_file "$WORK_DIR/keys.json" "$KEYS_FILE" || fail "could not write $KEYS_FILE"
      echo "bound cmd-n to $KEYS_OVERLAY_ACTION in keys.json (cmd-n was $KEYS_PREVIOUS)"
    fi
    if [ -z "$renderers" ]; then
      echo "installed: cmd-n asks for a folder for the new space (no sidebar to patch)"
    else
      echo "installed: the sidebar \"+\" asks for a folder for the new space (layout $CLONE_LAYOUT_NAME)"
    fi
  fi
  case "$KEY_STATE" in
    taken:*)
      echo "cmd-n is bound to ${KEY_STATE#taken:}, not to the stock $KEYS_STOCK_ACTION: left alone (a custom binding is never overridden)" ;;
    taken-several:*)
      echo "cmd-n is bound in more than one section of keys.json (${KEY_STATE#taken-several:}): left alone (a hand-bound chord is never overridden)" ;;
    missing)
      echo "$KEYS_FILE does not exist, cmd-n is skipped: add \"cmd-n\": \"$KEYS_OVERLAY_ACTION\" to the \"global\" section of a keys.json yourself" ;;
  esac

  # Herdr's own word on the result, in both paths: the mods checked (exit code only), then the
  # status, then a note when the layout clone or a renderer clone is older than the running Herdr.
  for r in $renderers; do
    set_renderer "$r"
    check_mod "$CLONE_DIR"
  done
  check_mod "$OVERLAY_DIR"
  show_status
  version_check
  clone_version_check
  # Herdr reads keys.json live: by now it has refused the file if it does not accept the binding.
  if [ "$need_keys" = 1 ] && keys_rejected; then
    fail "Herdr rejected keys.json with the cmd-n binding (the reason is in the keys.error file next to it): keys.json is restored. Add \"cmd-n\": \"$KEYS_OVERLAY_ACTION\" to it yourself, then re-run install"
  fi
  # This run did sidebar work (created or patched a renderer clone, its helpers, or the layout's
  # reference): the user must end on the clone — the run's product is what the sidebar shows, so a
  # user who went back to a stock layout is brought to the repaired "+" again. A repair of only the
  # plugin's own artifacts (the overlay mod, the cmd-n binding) changes nothing on screen and never
  # touches the shown layout: the stock layout the user switched to is a choice, not residue.
  # (With neither renderer there is no layout of this plugin's to show, so the shown one stays.)
  [ -n "$need_js$need_helpers$need_layout" ] && ensure_layout_shown
  finish_run
}

# --- refresh -----------------------------------------------------------------------------------
# After a Herdr or plugin update: re-create the renderer clones (whichever are installed — a home
# may hold one, or both after the layout changed between installs) from the current stock mods and
# re-apply the patch; replace the plugin's overlay mod with the plugin's copy. The previous clones
# are stashed under mods-old/, outside mods/ (which Herdr scans): the mods-old discipline of
# branch-switch. The layout clone is never touched, so manual layout edits and the other plugins'
# blocks survive refresh; neither is keys.json. Refresh never creates a renderer clone the layout
# does not reference (that is install's decision, not refresh's), but a missing overlay mod is
# installed: the cmd-n flow is the plugin's other half.

refresh_space_folder() {
  local r stash n did=""

  # What is there to refresh: the renderer clones whose folder is installed, and the overlay mod.
  local refresh_renderers=""
  for r in spaces sheet-side; do
    set_renderer "$r"
    [ -d "$CLONE_DIR" ] && refresh_renderers="$refresh_renderers $r"
  done
  if [ -z "$refresh_renderers" ] && [ ! -e "$OVERLAY_DIR" ]; then
    fail "nothing to refresh, run install first: neither mods/my-spaces, mods/my-sheet-side nor mods/$OVERLAY_MOD_NAME is in $HERDR_HOME"
  fi

  pre_flight
  # Validate the anchors before moving anything: a stashed clone with a broken anchor would have to
  # come back wholesale (rollback does restore it, but refusing here keeps the working clone running).
  for r in $refresh_renderers; do
    set_renderer "$r"
    require_mod_anchors "$STOCK_MOD_JS"
  done

  if [ -n "$refresh_renderers" ]; then
    mkdir -p "$OLD_MODS_DIR" || fail "cannot create $OLD_MODS_DIR"
  fi
  for r in $refresh_renderers; do
    set_renderer "$r"
    # The previous clone is stashed under mods-old/ (outside mods/, which Herdr scans); the stash
    # survives the run — it is the user's fallback until the new clone proves itself.
    stash="$OLD_MODS_DIR/$CLONE_MOD_NAME.old-$(date +%Y%m%d-%H%M%S)"
    n=1
    while [ -e "$stash" ]; do stash="$OLD_MODS_DIR/$CLONE_MOD_NAME.old-$(date +%Y%m%d-%H%M%S)-$n"; n=$((n + 1)); done
    STASHED_CLONES="$STASHED_CLONES$CLONE_MOD_NAME=$stash "
    mv "$CLONE_DIR" "$stash" \
      || { STASHED_CLONES="${STASHED_CLONES%$CLONE_MOD_NAME=$stash }"; fail "could not move $CLONE_DIR aside to $stash"; }
    echo "previous clone kept at $stash"

    # Let Herdr create the new clone from the current stock mod, then patch it exactly as install
    # does — the clone's own file is what gets patched, so the self-references Herdr's mod.clone
    # rewrote (sheet-side opens itself as an overlay) keep their rewritten names.
    CREATED_CLONES="$CREATED_CLONES $CLONE_MOD_NAME"
    herdr_clone mod "$STOCK_MOD_NAME" "$CLONE_MOD_NAME"
    [ -f "$CLONE_JS" ] || fail "Herdr did not create $CLONE_JS"
    compute_patched_clone "$CLONE_JS"
    stage_helpers

    write_helpers
    replace_file "$WORK_DIR/$CLONE_MOD_NAME.main.js" "$CLONE_JS" || fail "could not write $CLONE_JS"
    did="$did mods/$CLONE_MOD_NAME"
  done

  # The wrapper mod: the plugin's copy again (the plugin may have been updated too). Herdr's
  # generated files inside the folder survive the replace; a missing folder is installed.
  if ! overlay_ok; then
    stage_overlay
    place_overlay
  fi

  for r in $refresh_renderers; do
    set_renderer "$r"
    check_mod "$CLONE_DIR"
  done
  check_mod "$OVERLAY_DIR"
  show_status
  version_check
  finish_run
  if [ -n "$did" ]; then
    echo "refreshed:${did} re-created from the current stock mods and patched; mods/$OVERLAY_MOD_NAME is this plugin's copy"
  else
    echo "refreshed: mods/$OVERLAY_MOD_NAME is this plugin's copy"
  fi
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
  # The chord's binding is undone only while it still points at this plugin's overlay (a hand
  # rewrite to another action wins, with a message); any other chord bound to the overlay is
  # removed, because it would dangle once the mod is gone.
  local need_keys=0
  if [ -f "$KEYS_FILE" ]; then
    if [ "$(count_ours_bindings "$KEYS_FILE")" -ge 1 ]; then need_keys=1; fi
  fi
  local need_overlay=0
  [ -e "$OVERLAY_DIR" ] && need_overlay=1
  local need_note=0
  if [ -f "$NOTES_FILE" ] && grep -qF "$NOTE_START" "$NOTES_FILE"; then need_note=1; fi
  [ -z "$revert_renderers$remove_clones" ] && [ "$need_keys$need_overlay$need_note" = "000" ] || did_work=1

  pre_flight
  if [ "$did_work" = 0 ]; then
    echo "nothing to uninstall: neither mods/my-spaces, mods/my-sheet-side, mods/$OVERLAY_MOD_NAME, their sidebar blocks, the cmd-n binding nor the note is in $HERDR_HOME"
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
    if [ "$need_keys" = 1 ]; then
      stage_keys_restore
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

    # Write. The layout and the keys first (they point at the folders), then the shown layout this
    # plugin switched (nothing on screen may refer to a folder about to disappear), then the folders
    # set aside until the run is over, then the note.
    if [ -n "$revert_renderers" ]; then
      REMOVED_LAYOUT_REF=1
      replace_file "$WORK_DIR/my-layout.json" "$CLONE_LAYOUT" || fail "could not write $CLONE_LAYOUT"
      done="$done the spaces block of layouts/$CLONE_LAYOUT_NAME.json points at the stock renderer again,"
    fi
    if [ "$need_keys" = 1 ]; then
      REMOVED_KEYS=1
      replace_file "$WORK_DIR/keys.json" "$KEYS_FILE" || fail "could not write $KEYS_FILE"
      case "$KEYS_PREVIOUS" in
        absent) done="$done cmd-n is absent from keys.json again," ;;
        "$KEYS_STOCK_ACTION") done="$done cmd-n in keys.json is the stock $KEYS_STOCK_ACTION again," ;;
        fallback)
          done="$done cmd-n in keys.json is the stock $KEYS_STOCK_ACTION again,"
          echo "note: the note does not say what cmd-n was bound to before the install; the stock $KEYS_STOCK_ACTION (the only other value the override rule allows) is restored — remove the line by hand if the chord was unbound" ;;
        foreign) done="$done this plugin's chords are removed from keys.json," ;;
      esac
    fi
    if [ -n "$created_from" ] && [ "$SHOWN_BEFORE" = "$CLONE_LAYOUT_NAME" ] && [ -f "$HERDR_HOME/layouts/$created_from.json" ]; then
      SHOWN_CHANGED=1 SHOWN_TO=$created_from
      herdr_do layout.switch "{\"name\":\"$created_from\"}"
      [ "$HERDR_RC" -eq 0 ] || fail "Herdr could not show layout $created_from again (herdr-app do layout.switch exited $HERDR_RC): $(oneline "$WORK_DIR/out") $(oneline "$WORK_DIR/err")"
      done="$done layout $created_from is shown again,"
    elif [ -z "$created_from" ] && [ -n "$revert_renderers" ] && [ "$SHOWN_BEFORE" = "$CLONE_LAYOUT_NAME" ]; then
      # The note lost its creation marker (re-created or trimmed by hand). Unlike the keys fallback,
      # there is no safe default to act on: a layout the plugin cannot prove it created is never
      # switched away from. So the app stays on the clone, and the person is told — the keys path
      # prints the same kind of message for its lost cmd-n-previous line.
      echo "note: the note does not record that this plugin's install created $CLONE_LAYOUT_NAME, so the shown layout is left alone (a layout the plugin cannot prove it created is never switched away from); switch by hand if it should not stay shown: herdr-app do layout.switch '{\"name\":\"main\"}'"
    fi
    if [ -n "$remove_clones" ]; then
      for r in $remove_clones; do
        CLONE_ASIDES="$CLONE_ASIDES $r"
        mv "$HERDR_HOME/mods/$r" "$HERDR_HOME/mods/.$r.$$.old" \
          || { CLONE_ASIDES="${CLONE_ASIDES% $r}"; fail "could not remove $HERDR_HOME/mods/$r"; }
        done="$done mods/$r is removed,"
      done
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
  keys_cmd_n_taken_message
  show_status
  forget_changes
}

# --- main --------------------------------------------------------------------------------------
case "$MODE" in
  install) install_space_folder ;;
  refresh) refresh_space_folder ;;
  uninstall) uninstall_space_folder ;;
esac
