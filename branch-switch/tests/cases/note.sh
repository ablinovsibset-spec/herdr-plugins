# Tests of the agent note in $HERDR_APP_HOME/AGENTS.local.md: appended once, existing notes never rewritten,
# the files-drag block next to it left alone.

test_note_keeps_existing_notes_and_is_never_duplicated() {
  new_home
  printf '# My notes\n\nUse zsh everywhere.\n' > "$(notes_file)"
  local original
  original=$(cat "$(notes_file)")

  run_install install
  assert_status 0
  local notes
  notes=$(cat "$(notes_file)")
  [ "${notes#"$original"}" != "$notes" ] || fail "expected the original notes to be kept at the top"
  assert_note_once

  run_install install
  assert_status 0
  [ "$(cat "$(notes_file)")" = "$notes" ] || fail "expected a re-run not to touch the notes"
  run_install refresh
  assert_status 0
  [ "$(cat "$(notes_file)")" = "$notes" ] || fail "expected refresh not to duplicate the block"
  assert_note_once
}

test_note_is_written_when_the_notes_file_does_not_exist_yet() {
  new_home
  run_install install
  assert_status 0
  assert_note_once
  assert_stdout "appended the note to $(notes_file)"
  head -n 1 "$(notes_file)" | grep -qF "$NOTE_START" || fail "expected the block to start the new file"
}

test_note_coexists_with_the_files_drag_block() {
  new_home
  with_files_drag_note
  local files_drag_block
  files_drag_block=$(cat "$(notes_file)")
  run_install install
  assert_status 0
  assert_note_once
  # The files-drag block is still there, byte for byte, above ours.
  local notes
  notes=$(cat "$(notes_file)")
  [ "${notes#"$files_drag_block"}" != "$notes" ] || fail "expected the files-drag block to be kept at the top"
  assert_line_count "$(notes_file)" '<!-- files-drag start -->' 1
  assert_line_count "$(notes_file)" '<!-- files-drag end -->' 1
}

test_note_tells_an_agent_how_to_maintain_the_setup() {
  new_home
  run_install install
  assert_status 0
  local notes
  notes=$(notes_file)
  grep -qF 'mods/my-sheet-pane' "$notes" || fail "expected the note to name the pane-header clone"
  grep -qF 'stock `sheet-pane` mod' "$notes" || fail "expected the note to say what the clone was cloned from"
  grep -qF 'pane-branch.js' "$notes" || fail "expected the note to say where the edit lives"
  grep -qF 'readers.js' "$notes" || fail "expected the note to name the shared git reader"
  grep -qF 'branch-sync.svg' "$notes" || fail "expected the note to name the fetch button's icon"
  grep -qF 'focused pane' "$notes" || fail "expected the note to say whose repository the hotkey lists"
  grep -qF 'my-workspace-status' "$notes" || fail "expected the note to tell about the retired status-bar clone"
  grep -qF 'mods/branches' "$notes" || fail "expected the note to name the branches mod"
  grep -qF 'cmd-shift-g' "$notes" || fail "expected the note to name the hotkey"
  grep -qF 'Switch branch' "$notes" || fail "expected the note to name the palette entry"
  grep -qF 'layouts/my-layout.json' "$notes" || fail "expected the note to name the layout clone"
  grep -qF 'files-drag' "$notes" || fail "expected the note to mention the shared layout"
  grep -qF 'space-folder' "$notes" || fail "expected the note to mention space-folder in the shared layout"
  grep -qF 'keys.json' "$notes" || fail "expected the note to name keys.json"
  grep -qF 'install.sh" refresh' "$notes" || fail "expected the note to name the refresh command"
  grep -qF 'install.sh" uninstall' "$notes" || fail "expected the note to name the uninstall command"
  grep -qF 'branch-switch.refresh' "$notes" || fail "expected the note to name the plugin's refresh action"
  grep -qF 'branch-switch.uninstall' "$notes" || fail "expected the note to name the plugin's uninstall action"
  grep -qF 'anchor' "$notes" || fail "expected the note to explain the anchor message"
  grep -qF 'Do not patch stock files' "$notes" || fail "expected the note to warn against patching stock files"
  grep -qF 'layout.switch' "$notes" || fail "expected the note to explain the rollback"
  grep -qF 'ctrl-alt-shift-escape' "$notes" || fail "expected the note to mention Herdr's escape hatch"
  grep -qF 'herdr plugin list' "$notes" || fail "expected the note to say where the plugin path is found after an update"
}

test_note_names_the_script_by_its_own_location() {
  # The note must give an agent a command that works from any directory: the script's absolute path,
  # found by the script itself (not the working directory, not a placeholder).
  new_home
  mkdir -p "$TEST_ROOT/somewhere/else"
  OUT="$TEST_ROOT/stdout"; ERR="$TEST_ROOT/stderr"
  (cd "$TEST_ROOT/somewhere/else" && bash "$PLUGIN_DIR/install.sh" install) >"$OUT" 2>"$ERR"
  STATUS=$?
  assert_status 0
  local notes
  notes=$(notes_file)
  grep -qF "bash \"$PLUGIN_DIR/install.sh\"" "$notes" || fail "expected the note to name the script as \"$PLUGIN_DIR/install.sh\""
  grep -qF "bash \"$PLUGIN_DIR/install.sh\" refresh" "$notes" || fail "expected the note to name the refresh command with the absolute path"
  grep -qF "bash \"$PLUGIN_DIR/install.sh\" uninstall" "$notes" || fail "expected the note to name the uninstall command with the absolute path"
  assert_no_placeholder_path "$notes"
  # The path in the note is the script that ran.
  local command script
  command=$(grep -oE 'bash "[^"]*install\.sh"' "$notes" | head -n 1)
  script=${command#bash \"}; script=${script%\"}
  cmp "$script" "$PLUGIN_DIR/install.sh" || fail "expected the note to point at the script that ran, got: $script"
}

# assert_no_placeholder_path FILE: the agent note carries no unresolved placeholder for the script's location.
assert_no_placeholder_path() {
  ! grep -qE '<plugin-or-repo>|@@SCRIPT_DIR@@' "$1" || fail "expected no placeholder path in $1: $(grep -E '<plugin-or-repo>|@@SCRIPT_DIR@@' "$1")"
}

test_install_stays_in_place_when_only_the_note_cannot_be_written() {
  new_home
  mkdir "$(notes_file)" # cannot be appended to
  run_install install
  assert_nonzero
  assert_out "$(notes_file)"
  # The install itself worked, Herdr checked it: a failed note must not undo it.
  assert_plugin_files
  assert_keys_binding
  assert_shown my-layout
  assert_no_leftover_temp_files
}
