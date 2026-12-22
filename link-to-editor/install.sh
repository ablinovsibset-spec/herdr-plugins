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
# The line the order hint ends with: what the person pastes to their agent (ticket #35's wording).
PASTE_LINE='Read ~/.config/herdr-app/AGENTS.md, then in my layout put link-to-editor first in link_handlers'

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

# --- The layout scan ----------------------------------------------------------------------------
# At the end of install and refresh the layouts are read (never written): where the order puts this
# mod decides who sees a file click first. Layouts are JSON, parsed without jq — pretty-printed as
# Herdr re-serialises them, or compact as a hand edit may leave them.

# json_events FILE: the JSON of FILE as event lines, the one walk the scan's stream readers share
# (tab-separated) — root_array_events below filters it for layout_handlers and mod_has_file_rules;
# layout_cloned_from stays its own one-purpose text scan, by design. Events: "key DEPTH NAME" (a
# string a colon follows — a field name), "str DEPTH TEXT" (a value string), "obj DEPTH" /
# "arr DEPTH" (a block or an array opened, now at DEPTH), "end DEPTH" (one closed, back at DEPTH).
# The text is walked character by character, strings and escapes tracked, so nothing inside a string
# is an event — a value that merely contains braces or quotes is text. A string that closed is held
# until the next significant character says which it was: a colon makes it a key, anything else a
# value (whitespace never decides; a pending string at the end of the file is a value). DEPTH is the
# block nesting after the event — the root block is 1. The JSON Herdr writes or a person hand-edits
# is valid; the walk does not promise more.
json_events() {
  awk '
    BEGIN { OFS = "\t" }
    function emit(ev, d, t) { print ev, d, t }
    function flushpend(iskey) {
      if (!pend) return
      emit(iskey ? "key" : "str", penddepth, pendtok)
      pend = 0
    }
    {
      line = $0 "\n"
      for (c = 1; c <= length(line); c++) {
        ch = substr(line, c, 1)
        if (instr) {
          if (esc) { esc = 0; tok = tok ch; continue }
          if (ch == "\\") { esc = 1; continue }
          if (ch == "\"") {
            instr = 0
            pend = 1; penddepth = depth; pendtok = tok
            continue
          }
          tok = tok ch
          continue
        }
        if (ch == "\"") { flushpend(0); instr = 1; esc = 0; tok = ""; continue }
        if (ch == " " || ch == "\t" || ch == "\n" || ch == "\r") continue
        if (ch == ":") { flushpend(1); continue }
        flushpend(0)
        if (ch == "{" || ch == "[") { depth++; emit(ch == "{" ? "obj" : "arr", depth, ""); continue }
        if (ch == "}" || ch == "]") { depth--; emit("end", depth, ""); continue }
      }
    }
    END { flushpend(0) }' "$1" 2>/dev/null
}

# root_array_events NAME: the events of the ROOT "NAME" array — the key NAME at depth 1 opens the
# hunt, the array that follows it is the one read — as a filter over the event stream on stdin:
# "open DEPTH" when that array opens, then its events verbatim, "end DEPTH" when it closes — both
# events carrying the array's own depth (not the depth after the close, as the inner end events
# report); nothing outside the array passes. The one root-array capture, shared by the two stream
# readers below — a third reader calls the filter, it does not copy the capture block. A NAME nested
# in some block deeper down never passes depth 1, so it is that block's business, and a value that
# is not an array (a string, a block) never opens a capture.
root_array_events() {
  awk -F '\t' -v want="$1" '
    BEGIN { OFS = "\t" }
    {
      if ($1 == "key" && $2 == 1 && $3 == want) { expect = 1; next }
      if (expect) {
        expect = 0
        if ($1 == "arr") { arrdepth = $2; print "open", arrdepth; next }
      }
      if (arrdepth) {
        if ($1 == "end" && $2 < arrdepth) { print "end", arrdepth; arrdepth = 0; next }
        print
      }
    }'
}

# layout_handlers FILE: the string entries of the ROOT "link_handlers" array, one per line —
# root_array_events over the json_events stream, keeping the direct string entries: the str events
# at the array's own depth. Non-string entries and the empty string are not names (link.js filters
# both out).
layout_handlers() {
  json_events "$1" | root_array_events link_handlers | awk -F '\t' '
    $1 == "open" { arrdepth = $2; next }
    $1 == "str" && $2 == arrdepth { print $3 }'
}

# layout_cloned_from FILE: the layout FILE was cloned from (cloned_from.name), when it is a personal
# copy of one Herdr ships. Herdr's own layouts carry no cloned_from: nothing, meaning shipped (the
# first "name" after the first "cloned_from", read without jq, pretty or compact).
layout_cloned_from() {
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

# layout_has_personal_copy NAME: true when some layout records itself as a clone of layout NAME —
# the person works on the copy, so the shipped original is scanned only when no copy exists.
layout_has_personal_copy() {
  local f other
  for f in "$HERDR_HOME"/layouts/*.json; do
    [ -f "$f" ] || continue
    other=$(layout_cloned_from "$f")
    if [ -n "$other" ] && [ "$other" = "$1" ]; then return 0; fi
  done
  return 1
}

# names_ahead_of_mod NAMES...: collect into AHEAD the names standing ahead of the first
# link-to-editor in NAMES — all of them when it is not listed yet (the installer's usual case,
# before Herdr has added the mod), minus link-to-editor itself. Empty when nothing stands ahead:
# the list orderHint() builds its sentence from.
names_ahead_of_mod() {
  AHEAD=()
  local at=-1 idx=0 name
  for name in "$@"; do
    if [ "$name" = "$MOD_ID" ] && [ "$at" -eq -1 ]; then at=$idx; fi
    idx=$((idx + 1))
  done
  idx=0
  for name in "$@"; do
    if { [ "$at" -eq -1 ] || [ "$idx" -lt "$at" ]; } && [ "$name" != "$MOD_ID" ]; then
      AHEAD[${#AHEAD[@]}]="$name"
    fi
    idx=$((idx + 1))
  done
}

# mod_has_file_rules NAME: whether the installed mod NAME declares a file link rule — the only mods
# the order hint counts, since a URL-only mod ahead of this one never sees a file link. Answered
# from the mod's own mod.json the way link.js's hasFileRules parses it, over the same root-array
# capture the layout read uses (root_array_events on the json_events stream): an entry counts when
# its own "kind" key — at the top level of the entry object, the depth just inside the array — is
# immediately followed by the value "file". A "kind" nested deeper in some block is that block's
# business, and a string that merely contains it is text. This mod's rule claims every path.
# Text-level, no jq.
mod_has_file_rules() {
  [ "$1" = "$MOD_ID" ] && return 0
  local spec="$HERDR_HOME/mods/$1/mod.json"
  [ -f "$spec" ] || return 1
  json_events "$spec" | root_array_events link_handlers | awk -F '\t' '
    {
      if ($1 == "open") { entrydepth = $2 + 1; next }
      if ($1 == "key" && $2 == entrydepth && $3 == "kind") { kindkey = 1; next }
      if (kindkey) {
        if ($1 == "str" && $2 == entrydepth && $3 == "file") found = 1
        kindkey = 0
      }
    }
    END { exit found ? 0 : 1 }'
}

# join_commas NAMES...: the names joined with ", " into JOINED — the one join the hint sentence and
# the shipped-layout note share (orderHint() joins the same way). Tolerates an empty list; the
# callers that expand an array guard it first (bash 3.2 treats an empty array as unset under set -u).
join_commas() {
  JOINED=""
  local name
  for name in "$@"; do
    if [ -z "$JOINED" ]; then JOINED="$name"; else JOINED="$JOINED, $name"; fi
  done
}

# order_hint NAMES...: the sentence logic.js's orderHint() returns for these handlers — the wording
# the shared fixture (tests/fixtures/order-hint.tsv) pins for both suites: every name ahead of the
# first link-to-editor, joined ", ", singular "passes", plural "pass". Prints nothing when nothing
# stands ahead of it.
order_hint() {
  names_ahead_of_mod "$@"
  [ "${#AHEAD[@]}" -gt 0 ] || return 1
  local verb
  join_commas "${AHEAD[@]}"
  if [ "${#AHEAD[@]}" -eq 1 ]; then verb="passes"; else verb="pass"; fi
  printf 'link_handlers puts %s ahead of %s in this layout: file links reach %s first, and %s sees a click only when %s %s.\n' \
    "$JOINED" "$MOD_ID" "$JOINED" "$MOD_ID" "$JOINED" "$verb"
}

# scan_layouts: every layout's root link_handlers, and a word where the order buries this mod. One
# block per layout that puts a file-link mod ahead of link-to-editor: on a personal layout the
# sentence orderHint() returns and the line to paste to the person's agent; on a layout Herdr ships
# — which the person has no copy of, and whose link_handlers an install cannot reorder — a note that
# Herdr adds the mod itself at the next start and that the order must be checked then.
scan_layouts() {
  local f name cloned entry sentence
  local -a names=() filemods=()
  for f in "$HERDR_HOME"/layouts/*.json; do
    [ -f "$f" ] || continue
    name=${f##*/}; name=${name%.json}
    cloned=$(layout_cloned_from "$f")
    if [ -z "$cloned" ] && layout_has_personal_copy "$name"; then
      continue # a layout Herdr ships, but the person works on a copy of it: the copy is scanned
    fi
    names=()
    while IFS= read -r entry; do
      [ -n "$entry" ] || continue
      names[${#names[@]}]="$entry"
    done <<< "$(layout_handlers "$f")"
    # Nothing can stand ahead when this mod is first, so no mod.json is read at all (link.js's
    # self-check skips the same reads).
    if [ "${#names[@]}" -gt 0 ]; then names_ahead_of_mod "${names[@]}"; else AHEAD=(); fi
    [ "${#AHEAD[@]}" -gt 0 ] || continue
    filemods=()
    for entry in "${names[@]}"; do
      if mod_has_file_rules "$entry"; then filemods[${#filemods[@]}]="$entry"; fi
    done
    sentence=""
    if [ "${#filemods[@]}" -gt 0 ]; then
      sentence=$(order_hint "${filemods[@]}") || sentence=""
    fi
    [ -n "$sentence" ] || continue
    join_commas "${filemods[@]}"
    if [ -z "$cloned" ]; then
      echo "note: $name is a layout Herdr ships: Herdr adds $MOD_ID to its link_handlers itself at the next start, and the order must be checked then (the file-link mods listed there: $JOINED)."
    else
      printf '%s\n' "$sentence"
      printf '%s\n' "$PASTE_LINE"
    fi
  done
}

# --- The modes ----------------------------------------------------------------------------------

# install_or_refresh VERB: what the install and refresh modes share — herdr-app on PATH, the Herdr
# home in place, the plugin folder whole, the copy swapped in and checked (a failed check puts the
# previous copy back, above), the announcement, the layout scan. VERB is the announcement's first
# word: installed or refreshed.
install_or_refresh() {
  local verb="$1"
  command -v herdr-app > /dev/null 2>&1 \
    || fail "herdr-app is not on PATH: install Herdr desktop or add it to PATH"
  [ -d "$HERDR_HOME" ] \
    || fail "Herdr home $HERDR_HOME does not exist (HERDR_APP_HOME): start Herdr desktop once, or point HERDR_APP_HOME at its home"
  verify_plugin_files
  install_mod
  check_mod
  echo "$verb mods/$MOD_ID"
  scan_layouts
}

# install_link_to_editor: the default mode — copy the mod in, check it, scan the layouts (above).
install_link_to_editor() { install_or_refresh installed; }

# refresh_link_to_editor: after a plugin update — the same copy, check and order scan.
refresh_link_to_editor() { install_or_refresh refreshed; }

# uninstall_link_to_editor: remove the mod folder and nothing else — the mod's settings in the
# app's shared store stay (the plugin's README says so), and so does every layout.
uninstall_link_to_editor() {
  if [ -e "$MOD_DIR" ]; then
    rm -rf "$MOD_DIR"
    echo "removed mods/$MOD_ID (its settings in the shared store stay)"
  else
    echo "nothing to remove: mods/$MOD_ID is not installed"
  fi
}

# --- main ---------------------------------------------------------------------------------------
# Scratch outside the Herdr home, which Herdr watches; the traps above remove it on the way out.
# Asked for before any mode runs, so a mode that cannot get it says so through fail — in every
# mode, never a silent exit.
WORK_DIR=$(mktemp -d "${TMPDIR:-/tmp}/herdr-link-to-editor.XXXXXX") \
  || fail "cannot create a temporary directory"

case "$MODE" in
  install) install_link_to_editor ;;
  refresh) refresh_link_to_editor ;;
  uninstall) uninstall_link_to_editor ;;
esac
