#!/usr/bin/env bash
# files-drag (a plugin of ablinovsibset-spec/herdr-plugins): make every row of the Herdr desktop Files panel a drag source for terminals.
#
# Usage: install.sh [install|refresh]
#   install  (default) clone the stock Files mod and main layout, patch the clones (idempotent)
#   refresh  re-create the mod clone from the current stock mod and re-apply the patch
#   --help   show this help
# Works with HERDR_APP_HOME when set, otherwise ~/.config/herdr-app. Bash 3.2 + BSD awk/grep/sed only.

set -u

# --- Rollback state ----------------------------------------------------------------------------
# What this run has changed in the Herdr home so far. Set right BEFORE each change, so a failure in
# the middle of a change still restores a sane state. Herdr keeps working on the last working version.
CREATED_MOD=0       # this run cloned mods/my-files
CREATED_LAYOUT=0    # this run cloned layouts/my-layout.json
PATCHED_MOD=0       # this run replaced mods/my-files/main.js (backup: $WORK_DIR/mod-main.js.bak)
PATCHED_LAYOUT=0    # this run replaced layouts/my-layout.json (backup: $WORK_DIR/my-layout.json.bak)
TEMP_FILE=""        # a hidden temporary file in the Herdr home on its way onto a target (replace_file)
KEEP_WORK_DIR=0     # a rollback could not restore a backup: keep $WORK_DIR (and the backup) for the person
SHOWN_BEFORE=""     # the layout Herdr showed before this run
SHOWN_CHANGED=0     # this run switched the shown layout (layout.clone switches too)
STASHED_MOD=""      # refresh: where the previous mod clone was moved to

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
  [ "$CREATED_MOD$CREATED_LAYOUT$PATCHED_MOD$PATCHED_LAYOUT$SHOWN_CHANGED" = "00000" ] && [ -z "$STASHED_MOD$TEMP_FILE" ] && return 0
  echo "rolling back: restoring $HERDR_HOME to the state before this run" >&2
  if [ "$SHOWN_CHANGED" = 1 ]; then
    if [ -z "$SHOWN_BEFORE" ]; then
      echo "rollback: the layout shown before this run is unknown; check 'herdr-app status' and switch if needed" >&2
    elif [ "$SHOWN_BEFORE" != "$CLONE_LAYOUT_NAME" ] && ! herdr-app 'do' layout.switch "{\"name\":\"$SHOWN_BEFORE\"}" >/dev/null 2>&1; then
      echo "rollback: could not show layout $SHOWN_BEFORE again; run: herdr-app do layout.switch '{\"name\":\"$SHOWN_BEFORE\"}'" >&2
    fi
  fi
  if [ "$CREATED_LAYOUT" = 1 ]; then
    rm -rf "$CLONE_LAYOUT"
  elif [ "$PATCHED_LAYOUT" = 1 ]; then
    if ! replace_file "$WORK_DIR/my-layout.json.bak" "$CLONE_LAYOUT"; then
      KEEP_WORK_DIR=1
      echo "rollback: could not restore $CLONE_LAYOUT, the backup is kept at $WORK_DIR/my-layout.json.bak" >&2
    fi
  fi
  if [ -n "$STASHED_MOD" ]; then
    rm -rf "$CLONE_MOD_DIR"
    mv "$STASHED_MOD" "$CLONE_MOD_DIR" || echo "rollback: the previous mod clone is kept at $STASHED_MOD; move it back to $CLONE_MOD_DIR" >&2
  elif [ "$CREATED_MOD" = 1 ]; then
    rm -rf "$CLONE_MOD_DIR"
  elif [ "$PATCHED_MOD" = 1 ]; then
    if ! replace_file "$WORK_DIR/mod-main.js.bak" "$CLONE_MOD_JS"; then
      KEEP_WORK_DIR=1
      echo "rollback: could not restore $CLONE_MOD_JS, the backup is kept at $WORK_DIR/mod-main.js.bak" >&2
    fi
  fi
  [ -z "$TEMP_FILE" ] || rm -f "$TEMP_FILE"
  return 0
}

# forget_changes: the install/refresh worked and was verified by Herdr; from here on a failure must
# not undo it (e.g. a note that cannot be written).
forget_changes() {
  CREATED_MOD=0 CREATED_LAYOUT=0 PATCHED_MOD=0 PATCHED_LAYOUT=0 TEMP_FILE="" SHOWN_CHANGED=0 STASHED_MOD=""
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
  -h | --help | help)
    cat <<'EOF'
Usage: install.sh [install|refresh]

  install  (default) Clone the stock Herdr Files mod and main layout, patch the clones so any
            Files-panel row can be dragged onto a terminal panel, and show the cloned layout.
            Re-running it changes nothing when everything is already in place.
  refresh  Re-create the mod clone from the current stock Files mod and re-apply the patch
            (the previous clone is kept under mods-old/). The layout clone is left alone.

Home: $HERDR_APP_HOME or ~/.config/herdr-app
EOF
    exit 0 ;;
  *)
    echo "install.sh: unexpected argument '$1' (expected install or refresh)" >&2
    echo "Usage: install.sh [install|refresh]" >&2
    exit 2 ;;
esac
if [ $# -gt 1 ]; then
  echo "install.sh: unexpected argument '$2' (only one mode, install or refresh, is accepted)" >&2
  echo "Usage: install.sh [install|refresh]" >&2
  exit 2
fi

# --- Where things live -------------------------------------------------------------------------

# This script's own directory, wherever it was started from (the TUI runs it with the plugin root as its
# working directory, a person from anywhere). The agent note and the re-clone instruction name it.
SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd) || fail "cannot tell where this script is ($0)"
export SCRIPT_DIR

# Herdr home: HERDR_APP_HOME when set (made absolute, the script may run from any directory),
# otherwise Herdr desktop's default.
if [ -n "${HERDR_APP_HOME:-}" ]; then HERDR_HOME="$HERDR_APP_HOME"; else HERDR_HOME="${HOME:-}/.config/herdr-app"; fi
case "$HERDR_HOME" in
  /*) ;;
  *) HERDR_HOME=$(cd "$HERDR_HOME" 2>/dev/null && pwd) || HERDR_HOME="$PWD/$HERDR_HOME" ;;
esac

command -v herdr-app > /dev/null 2>&1 || fail "herdr-app is not on PATH: install Herdr desktop (0.1.16 or newer) or add it to PATH"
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
OLD_MODS_DIR="$HERDR_HOME/mods-old"

# The stock Files mod builds files and folders with one row builder; this is its click handler line.
# Every tree row becomes a drag source for the row's absolute path on the panel's machine.
export MOD_ANCHOR='.on_click((_e, cx) => entry.dir ? this.toggle(path, cx) : this.show(path, cx))'
export MOD_INSERT='        .drag_paths([`${this.root}/${path}`], { on: this.on })'
# The Files block of the stock main layout keeps its id ("files") and only points at the mod clone.
export LAYOUT_ANCHOR='"mod": "files"'
export LAYOUT_REPLACEMENT='"mod": "my-files"'
# plantuml-preview lives in the same Files clone; this line opens its block there. refresh drops
# that block (only the drag patch is re-applied), so the note below names how to re-run its install.
NEIGHBOR_PREVIEW_MARKER='// plantuml-preview: start'
# The command the neighbor note names (the slug appears once, here).
NEIGHBOR_REINSTALL_CMD='herdr plugin install ablinovsibset-spec/herdr-plugins/plantuml-preview'

# Scratch space for Herdr output, patched files and backups: outside the Herdr home, which Herdr watches.
WORK_DIR=$(mktemp -d "${TMPDIR:-/tmp}/herdr-files-drag.XXXXXX") || fail "cannot create a temporary directory"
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

# --- The edits ---------------------------------------------------------------------------------

# count_lines_with TEXT FILE: number of lines of FILE containing the fixed string TEXT (0 when none
# or FILE cannot be read).
count_lines_with() {
  local n
  n=$(grep -cF -- "$1" "$2" 2>/dev/null) || n=0
  printf '%s\n' "${n:-0}"
}

# require_anchor TEXT FILE: TEXT must be on exactly one line of FILE, or the script refuses.
require_anchor() {
  local n
  [ -f "$2" ] || fail "$2 not found: it is the stock file this script patches a clone of"
  n=$(count_lines_with "$1" "$2")
  if [ "$n" -eq 0 ]; then
    fail "anchor not found in $2 ($1): Herdr's stock file changed, this script needs a new anchor. Nothing was patched"
  elif [ "$n" -ne 1 ]; then
    fail "anchor found $n times in $2 ($1): refusing to patch, the edit would not be unique. Nothing was patched"
  fi
}

# patch_mod SRC DST: DST is SRC with the drag source inserted right after the row's click handler.
patch_mod() {
  awk 'index($0, ENVIRON["MOD_ANCHOR"]) { print; print ENVIRON["MOD_INSERT"]; next } { print }' "$1" > "$2"
}

# patch_layout SRC DST: DST is SRC with the Files block's "mod" pointed at the clone.
patch_layout() {
  awk '{
    i = index($0, ENVIRON["LAYOUT_ANCHOR"])
    if (i) $0 = substr($0, 1, i - 1) ENVIRON["LAYOUT_REPLACEMENT"] substr($0, i + length(ENVIRON["LAYOUT_ANCHOR"]))
    print
  }' "$1" > "$2"
}

# verify_patched_mod FILE / verify_patched_layout FILE: the computed edit is exactly what was intended.
verify_patched_mod() {
  [ "$(count_lines_with "$MOD_ANCHOR" "$1")" -eq 1 ] || fail "internal error: the click handler is not unique in the patched mod, nothing was written"
  [ "$(count_lines_with "$MOD_INSERT" "$1")" -eq 1 ] || fail "internal error: the drag source is not unique in the patched mod, nothing was written"
}

verify_patched_layout() {
  [ "$(count_lines_with "$LAYOUT_ANCHOR" "$1")" -eq 0 ] || fail "internal error: the stock mod reference is still in the patched layout, nothing was written"
  [ "$(count_lines_with "$LAYOUT_REPLACEMENT" "$1")" -eq 1 ] || fail "internal error: the mod clone reference is not unique in the patched layout, nothing was written"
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
      (install clones main as my-layout again, re-applies the edit and shows it. Or, by hand:
        herdr-app do layout.clone '{"name":"main","as":"my-layout"}' once the old clone is gone, then re-run install.)
EOF
}

# --- The agent note ----------------------------------------------------------------------------

# with_script_dir: copy stdin to stdout with every @@SCRIPT_DIR@@ replaced by the script's own directory.
# ENVIRON (not awk -v): a path is taken literally, backslashes and ampersands included.
with_script_dir() {
  awk -v p='@@SCRIPT_DIR@@' '{ while ((i = index($0, p)) > 0) $0 = substr($0, 1, i - 1) ENVIRON["SCRIPT_DIR"] substr($0, i + length(p)); print }'
}

# write_note: append the marked block to the agent's notes once; never rewrite the file.
write_note() {
  if [ -f "$NOTES_FILE" ] && grep -qF '<!-- files-drag start -->' "$NOTES_FILE"; then
    return 0
  fi
  {
    [ -f "$NOTES_FILE" ] && [ -s "$NOTES_FILE" ] && printf '\n'
    cat <<'NOTE' | with_script_dir
<!-- files-drag start -->
## Files panel: drag any row onto a terminal (files-drag)

- `mods/my-files` is a clone of the stock `files` mod with one line added to `main.js`: every tree
  row (file or folder) calls ``.drag_paths([`${this.root}/${path}`], { on: this.on })``, so it can be
  dragged onto any terminal panel. Herdr prints the absolute quoted path there without Enter.
- `layouts/my-layout.json` is a clone of the stock `main` layout whose Files block points at
  `my-files` (`"mod": "my-files"`; the block id stays `files`). It is the shown layout.
- Both clones belong to the user: Herdr never updates them. They were created by Herdr's own
  `mod.clone` / `layout.clone` commands, which the script re-runs after checking they are missing.
- Install (idempotent): `bash "@@SCRIPT_DIR@@/install.sh"`, or with the TUI plugin installed
  `herdr plugin action invoke files-drag.install`. The path is the script's own directory: the `files-drag`
  folder of a clone of `ablinovsibset-spec/herdr-plugins`, or the installed plugin directory; after a plugin update or reinstall
  it may change (`herdr plugin list`).
- Refresh after a Herdr update (re-creates `mods/my-files` from the current stock mod and re-applies
  the line; the previous clone is kept as `mods-old/my-files.old-<time>`; `layouts/my-layout.json`
  is not touched): `bash "@@SCRIPT_DIR@@/install.sh" refresh`, or `herdr plugin action invoke files-drag.refresh`.
- If the script says the anchor was not found, Herdr's stock mod or layout changed: the script needs
  a new anchor. Do not patch stock files (Herdr rewrites them on every start).
- Rollback: `herdr-app do layout.switch '{"name":"main"}'` (or Herdr's `ctrl-alt-shift-escape`),
  then delete `mods/my-files` and `layouts/my-layout.json` if they are not wanted, and this block.
<!-- files-drag end -->
NOTE
  } >> "$NOTES_FILE" || fail "could not append the note to $NOTES_FILE"
  echo "appended the note to $NOTES_FILE"
}

# --- How both modes end ------------------------------------------------------------------------

# verify_with_herdr: the clones are in place. Herdr's own check of the mod clone, then the note on a
# layout clone that an older Herdr made (in both modes).
verify_with_herdr() {
  check_mod
  version_check
}

# finish_run: the install/refresh is done and verified. Print Herdr's status; from here on a failure
# must not undo the work (the changes are forgotten), then the agent note is written.
finish_run() {
  show_status
  forget_changes
  write_note
}

# --- install -----------------------------------------------------------------------------------

install_drag() {
  local mod_state=missing layout_state=missing need_mod=0 need_layout=0

  if [ -d "$CLONE_MOD_DIR" ]; then
    [ -f "$CLONE_MOD_JS" ] || fail "$CLONE_MOD_JS is missing: mods/my-files is not a working clone. Remove the folder and re-run, or run 'install.sh refresh'"
    if [ "$(count_lines_with "$MOD_INSERT" "$CLONE_MOD_JS")" -gt 0 ]; then mod_state=patched; else mod_state=unpatched; fi
  fi
  if [ -f "$CLONE_LAYOUT" ]; then
    if [ "$(count_lines_with "$LAYOUT_REPLACEMENT" "$CLONE_LAYOUT")" -gt 0 ]; then layout_state=patched; else layout_state=unpatched; fi
  fi
  [ "$mod_state" = patched ] || need_mod=1
  [ "$layout_state" = patched ] || need_layout=1

  if [ "$need_mod" = 0 ] && [ "$need_layout" = 0 ]; then
    # Everything is in place: change nothing, switch nothing.
    echo "already installed: mods/my-files and layouts/my-layout.json are patched, nothing to do"
  else
    pre_flight
    # Validate the anchors on the stock sources before creating anything.
    if [ "$need_mod" = 1 ]; then require_anchor "$MOD_ANCHOR" "$STOCK_MOD_JS"; fi
    if [ "$need_layout" = 1 ]; then require_anchor "$LAYOUT_ANCHOR" "$STOCK_LAYOUT"; fi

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
    if [ "$need_mod" = 1 ]; then
      require_anchor "$MOD_ANCHOR" "$CLONE_MOD_JS"
      patch_mod "$CLONE_MOD_JS" "$WORK_DIR/mod-main.js" || fail "could not compute the patched mod"
      verify_patched_mod "$WORK_DIR/mod-main.js"
      [ "$CREATED_MOD" = 1 ] || cp "$CLONE_MOD_JS" "$WORK_DIR/mod-main.js.bak" || fail "could not back up $CLONE_MOD_JS"
    fi
    if [ "$need_layout" = 1 ]; then
      require_anchor "$LAYOUT_ANCHOR" "$CLONE_LAYOUT"
      patch_layout "$CLONE_LAYOUT" "$WORK_DIR/my-layout.json" || fail "could not compute the patched layout"
      verify_patched_layout "$WORK_DIR/my-layout.json"
      [ "$CREATED_LAYOUT" = 1 ] || cp "$CLONE_LAYOUT" "$WORK_DIR/my-layout.json.bak" || fail "could not back up $CLONE_LAYOUT"
    fi
    if [ "$need_mod" = 1 ]; then
      PATCHED_MOD=1
      replace_file "$WORK_DIR/mod-main.js" "$CLONE_MOD_JS" || fail "could not write $CLONE_MOD_JS"
    fi
    if [ "$need_layout" = 1 ]; then
      PATCHED_LAYOUT=1
      replace_file "$WORK_DIR/my-layout.json" "$CLONE_LAYOUT" || fail "could not write $CLONE_LAYOUT"
    fi
    echo "installed: drag any Files-panel row onto a terminal panel (layout $CLONE_LAYOUT_NAME)"
  fi

  verify_with_herdr
  # This run did some work (US20): the user must end on the clone, even when only the mod was repaired.
  if [ "$need_mod" = 1 ] || [ "$need_layout" = 1 ]; then ensure_layout_shown; fi
  finish_run
}

# --- refresh -----------------------------------------------------------------------------------
# Re-create only the mod clone, from the current stock Files mod (it changed with a Herdr update).
# The previous clone is set aside under mods-old/ (outside mods/, which Herdr scans); the layout
# clone is not touched, so manual layout edits survive.
refresh_mod() {
  local stash n neighbor_preview=0
  [ -d "$CLONE_MOD_DIR" ] || fail "nothing to refresh, run install first: $CLONE_MOD_DIR does not exist"
  pre_flight
  require_anchor "$MOD_ANCHOR" "$STOCK_MOD_JS"

  # Remember, before the clone is set aside, whether it carried a plantuml-preview block: refresh
  # re-applies only the drag patch, so that block is dropped with the old clone.
  [ "$(count_lines_with "$NEIGHBOR_PREVIEW_MARKER" "$CLONE_MOD_JS")" -gt 0 ] && neighbor_preview=1

  mkdir -p "$OLD_MODS_DIR" || fail "cannot create $OLD_MODS_DIR"
  stash="$OLD_MODS_DIR/$CLONE_MOD_NAME.old-$(date +%Y%m%d-%H%M%S)"
  n=1
  while [ -e "$stash" ]; do stash="$OLD_MODS_DIR/$CLONE_MOD_NAME.old-$(date +%Y%m%d-%H%M%S)-$n"; n=$((n + 1)); done
  STASHED_MOD="$stash"
  mv "$CLONE_MOD_DIR" "$stash" || { STASHED_MOD=""; fail "could not move $CLONE_MOD_DIR aside to $stash"; }
  echo "previous clone kept at $stash"

  CREATED_MOD=1
  herdr_clone mod files "$CLONE_MOD_NAME"
  [ -f "$CLONE_MOD_JS" ] || fail "Herdr did not create $CLONE_MOD_JS"
  require_anchor "$MOD_ANCHOR" "$CLONE_MOD_JS"
  patch_mod "$CLONE_MOD_JS" "$WORK_DIR/mod-main.js" || fail "could not compute the patched mod"
  verify_patched_mod "$WORK_DIR/mod-main.js"
  PATCHED_MOD=1
  replace_file "$WORK_DIR/mod-main.js" "$CLONE_MOD_JS" || fail "could not write $CLONE_MOD_JS"

  verify_with_herdr
  finish_run
  echo "refreshed: mods/my-files was re-created from the current stock Files mod and patched"
  # The neighbor rule (US45): the preview never vanishes silently. This only names the command;
  # this installer never runs another installer.
  if [ "$neighbor_preview" = 1 ]; then
    echo "note: the previous clone carried a plantuml-preview block; this refresh dropped it, re-run plantuml-preview's install to restore it: $NEIGHBOR_REINSTALL_CMD"
  fi
}

# --- main --------------------------------------------------------------------------------------
if [ "$MODE" = refresh ]; then refresh_mod; else install_drag; fi
