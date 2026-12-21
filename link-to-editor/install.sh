#!/usr/bin/env bash
# link-to-editor (a plugin of ablinovsibset-spec/herdr-plugins): a clicked file path in a terminal
# opens in the person's editor at the line. This script installs the plugin's Herdr desktop mod.
#
# Usage: install.sh [install|refresh|uninstall]
#   install    (default) copy the plugin's mod into $HERDR_APP_HOME/mods/link-to-editor, replacing
#              an older copy, and run herdr-app check on it; then read the layouts and, when another
#              file-link mod stands ahead of link-to-editor in one, print the order hint
#   refresh    the same copy, check and order scan, for after a plugin update
#   uninstall  delete mods/link-to-editor and nothing else (the mod's settings in the shared store
#              stay — the plugin's README says so)
#   --help     show this help
# Works with HERDR_APP_HOME when set, otherwise ~/.config/herdr-app. Bash 3.2 + BSD awk/grep/sed
# only, no jq. The installer never writes a layout.

set -u

case "${1:-}" in
  install | "") MODE=install ;;
  refresh) MODE=refresh ;;
  uninstall) MODE=uninstall ;;
  -h | --help | help)
    cat <<'EOF'
Usage: install.sh [install|refresh|uninstall]

  install    (default) Copy the plugin's mod into the Herdr home as mods/link-to-editor (an older
             copy is replaced) and run herdr-app check on it. Then read the layouts: when another
             file-link mod stands ahead of link-to-editor in a layout's link_handlers, the order
             hint is printed — one sentence and a line to paste to your agent. Herdr itself is
             never asked to change a layout.
  refresh    After a plugin update: the same copy, check and order scan.
  uninstall  Delete mods/link-to-editor and nothing else. The mod's settings in the app's shared
             store stay; a later install finds them.

Home: $HERDR_APP_HOME or ~/.config/herdr-app
Needs herdr-app on PATH for install and refresh (uninstall works without it).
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

# --- Where things live --------------------------------------------------------------------------

# This script's own directory, wherever it was started from (the TUI runs it with the plugin root as
# its working directory, a person from anywhere): the mod to install sits next to it.
SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd) || exit 1

# Herdr home: HERDR_APP_HOME when set (made absolute, the script may run from any directory),
# otherwise Herdr desktop's default.
if [ -n "${HERDR_APP_HOME:-}" ]; then HERDR_HOME="$HERDR_APP_HOME"; else HERDR_HOME="${HOME:-}/.config/herdr-app"; fi
case "$HERDR_HOME" in
  /*) ;;
  *) HERDR_HOME=$(cd "$HERDR_HOME" 2>/dev/null && pwd) || HERDR_HOME="$PWD/$HERDR_HOME" ;;
esac

MOD_ID=link-to-editor
MOD_FILES="mod.json link.js main.js logic.js presets.js"
PLUGIN_MOD_DIR="$SCRIPT_DIR/mods/$MOD_ID"
MOD_DIR="$HERDR_HOME/mods/$MOD_ID"

# --- Copy state ---------------------------------------------------------------------------------
# What this run is carrying through the swap: the previous installed copy waits under a hidden name
# in mods/ until the check of the new one has passed (Herdr ignores hidden names), so a failed check
# costs the person nothing — the last working version stays installed.
PREVIOUS_ASIDE="" # where the previous mods/link-to-editor waits ("" when nothing was set aside)
TEMP_DIR=""       # the staged copy's hidden name in mods/ on its way into place
WORK_DIR=""       # scratch outside the Herdr home, which Herdr watches

# cleanup: what an interrupted run would leave behind is gone on the way out. When the installed
# folder is missing (killed between setting the old copy aside and moving the new one in), the old
# copy goes back first.
cleanup() {
  [ -z "$TEMP_DIR" ] || rm -rf "$TEMP_DIR"
  if [ -n "$PREVIOUS_ASIDE" ]; then
    if [ ! -e "$MOD_DIR" ] && mv "$PREVIOUS_ASIDE" "$MOD_DIR" 2>/dev/null; then
      :
    else
      rm -rf "$PREVIOUS_ASIDE"
    fi
    PREVIOUS_ASIDE=""
  fi
  [ -z "$WORK_DIR" ] || rm -rf "$WORK_DIR"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM HUP

# fail MESSAGE...: report and exit 1, putting the previous mod copy back in place first.
fail() {
  printf 'install.sh: error: %s\n' "$*" >&2
  if [ -n "$PREVIOUS_ASIDE" ]; then
    rm -rf "$MOD_DIR"
    if mv "$PREVIOUS_ASIDE" "$MOD_DIR" 2>/dev/null; then
      echo "install.sh: the previous copy of mods/$MOD_ID is back in place" >&2
    else
      echo "install.sh: the previous mod copy is kept at $PREVIOUS_ASIDE; move it back to $MOD_DIR" >&2
    fi
    PREVIOUS_ASIDE=""
  fi
  exit 1
}

# --- The copy -----------------------------------------------------------------------------------

# verify_plugin_files: the plugin folder must be whole — its five files are what gets installed.
verify_plugin_files() {
  local f
  for f in $MOD_FILES; do
    [ -f "$PLUGIN_MOD_DIR/$f" ] \
      || fail "the plugin's file mods/$MOD_ID/$f is missing: the plugin folder is incomplete, re-install it"
  done
}

# install_mod: stage a fresh copy of exactly the mod's five files outside the Herdr home, then swap
# it into place: the previous copy aside (kept for a failed check), the staged copy in through a
# hidden name Herdr ignores.
install_mod() {
  local f staged="$WORK_DIR/mod"
  mkdir "$staged" || fail "cannot stage the mod copy"
  for f in $MOD_FILES; do
    cp "$PLUGIN_MOD_DIR/$f" "$staged/$f" || fail "could not copy the plugin's $f"
    cmp -s "$staged/$f" "$PLUGIN_MOD_DIR/$f" || fail "could not copy the plugin's $f"
  done
  TEMP_DIR="$HERDR_HOME/mods/.$MOD_ID.$$.tmp"
  rm -rf "$TEMP_DIR"
  mv "$staged" "$TEMP_DIR" || fail "could not move the mod copy into $HERDR_HOME/mods"
  if [ -e "$MOD_DIR" ]; then
    PREVIOUS_ASIDE="$HERDR_HOME/mods/.$MOD_ID.$$.old"
    mv "$MOD_DIR" "$PREVIOUS_ASIDE" || fail "could not set the previous mod copy aside"
  fi
  mv "$TEMP_DIR" "$MOD_DIR" || fail "could not move the mod copy into place"
  TEMP_DIR=""
}

# check_mod: Herdr's own check of the installed folder. Judged by the exit code only: a WARN line
# on stderr is normal. On failure the previous copy goes back (fail does it) — Herdr keeps working
# on the last working version.
check_mod() {
  herdr-app check "$MOD_DIR"
  local rc=$?
  [ "$rc" -eq 0 ] || fail "Herdr's check of the installed mod failed (herdr-app check exited $rc): the previous copy of mods/$MOD_ID is put back"
}

# uninstall_mod: remove the mod folder and nothing else — the mod's settings in the app's shared
# store stay (the plugin's README says so), and so does every layout.
uninstall_mod() {
  if [ -e "$MOD_DIR" ]; then
    rm -rf "$MOD_DIR"
    echo "removed mods/$MOD_ID (its settings in the shared store stay)"
  else
    echo "nothing to remove: mods/$MOD_ID is not installed"
  fi
}

# --- The modes ----------------------------------------------------------------------------------

WORK_DIR=$(mktemp -d "${TMPDIR:-/tmp}/herdr-link-to-editor.XXXXXX") || exit 1

case "$MODE" in
  install | refresh)
    command -v herdr-app > /dev/null 2>&1 \
      || fail "herdr-app is not on PATH: install Herdr desktop or add it to PATH"
    [ -d "$HERDR_HOME" ] \
      || fail "Herdr home $HERDR_HOME does not exist (HERDR_APP_HOME): start Herdr desktop once, or point HERDR_APP_HOME at its home"
    verify_plugin_files
    install_mod
    check_mod
    if [ "$MODE" = refresh ]; then
      echo "refreshed mods/$MOD_ID"
    else
      echo "installed mods/$MOD_ID"
    fi
    ;;
  uninstall)
    uninstall_mod
    ;;
esac
