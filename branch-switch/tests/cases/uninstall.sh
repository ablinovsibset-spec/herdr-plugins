# Tests of `install.sh uninstall`: it returns what install changed and nothing else. my-layout and
# my-files may belong to files-drag: the layout is only edited, never re-created or switched away from.

# uninstall_home: a home with the plugin installed over a files-drag layout, with the files-drag note.
uninstall_home() {
  new_home
  with_files_drag_layout
  with_files_drag_note
  run_install install
  assert_status 0
  stub_log_clear
}

test_uninstall_returns_the_status_bar_the_hotkey_the_folders_and_the_note() {
  uninstall_home
  local files_drag_block files_drag_mod
  files_drag_block=$(files_drag_note_text)
  files_drag_mod=$(cksum "$HERDR_APP_HOME/mods/my-files/main.js")
  run_install uninstall
  assert_status 0
  assert_stdout "uninstalled"

  # The status block of my-layout points at the stock mod again; the Files block still at my-files.
  assert_line_count "$(layout_file)" '"mod": "workspace-status"' 1
  assert_line_count "$(layout_file)" '"mod": "my-workspace-status"' 0
  assert_line_count "$(layout_file)" '"mod": "my-files"' 1
  assert_line_count "$(layout_file)" '"id": "status"' 1
  # The hotkey is gone and the file is as it was before the install, comma included.
  assert_keys_unchanged
  assert_missing "$HERDR_APP_HOME/keys.json.error"
  # Both mod folders are gone; the stock mod stays.
  assert_missing "$(clone_dir)"
  assert_missing "$(branches_dir)"
  assert_exists "$HERDR_APP_HOME/mods/workspace-status/main.js"
  # The plugin's block is gone from the notes; the files-drag block is as it was.
  assert_no_note
  [ "$(cat "$(notes_file)")" = "$files_drag_block" ] || fail "expected the files-drag note to be kept as it was"
  # files-drag's mod clone and the shown layout are untouched.
  [ "$(cksum "$HERDR_APP_HOME/mods/my-files/main.js")" = "$files_drag_mod" ] || fail "expected mods/my-files to be untouched"
  assert_shown my-layout
  assert_stub_calls 'do layout.clone' 0
  assert_stub_calls 'do layout.switch' 0
  assert_nothing_stashed
  assert_no_leftover_temp_files
  # Herdr's view of the result is shown.
  assert_stdout '"errors": []'
}

test_uninstall_leaves_the_shown_layout_alone_when_the_user_is_on_main() {
  uninstall_home
  stub_show main
  run_install uninstall
  assert_status 0
  assert_shown main
  assert_stub_calls 'do layout.switch' 0
}

test_uninstall_with_nothing_installed_changes_nothing() {
  new_home
  local before
  before=$(snapshot)
  run_install uninstall
  assert_status 0
  assert_out "nothing to uninstall"
  [ "$(snapshot)" = "$before" ] || fail "expected no file to change"
  assert_stdout '"errors": []'
  assert_nothing_stashed
}

test_uninstall_removes_a_binding_another_chord_has_too() {
  # uninstall removes every binding whose action opens branches, whichever chord it is on.
  installed_home
  KEYS_ACTION="mod.open:branches" awk '
    function out(s) { if (n++) printf "\n"; printf "%s", s }
    { out($0); if ($0 == "  \"global\": {") out("    \"cmd-alt-g\": \"" ENVIRON["KEYS_ACTION"] "\",") }' "$(keys_file)" > "$TEST_ROOT/keys.json" \
    && mv "$TEST_ROOT/keys.json" "$(keys_file)"
  assert_line_count "$(keys_file)" 'mod.open:branches' 2
  run_install uninstall
  assert_status 0
  assert_line_count "$(keys_file)" 'mod.open:branches' 0
  assert_line_count "$(keys_file)" 'cmd-shift-g' 0
  assert_line_count "$(keys_file)" 'cmd-alt-g' 0
  assert_json_balanced "$(keys_file)"
}

test_uninstall_keeps_a_hotkey_rewritten_by_hand_to_another_action() {
  installed_home
  sed 's/"cmd-shift-g": "mod.open:branches"/"cmd-shift-g": "app.settings"/' "$(keys_file)" > "$TEST_ROOT/keys.json" && mv "$TEST_ROOT/keys.json" "$(keys_file)"
  local before
  before=$(keys_checksum)
  run_install uninstall
  assert_status 0
  [ "$(keys_checksum)" = "$before" ] || fail "expected the rewritten binding to stay"
  assert_out "cmd-shift-g is bound to app.settings, not to branches: left alone"
}

test_uninstall_leaves_a_layout_whose_status_block_was_changed_by_hand() {
  installed_home
  sed 's/"mod": "my-workspace-status"/"mod": "my-status-tweak"/' "$(layout_file)" > "$TEST_ROOT/layout.json" && mv "$TEST_ROOT/layout.json" "$(layout_file)"
  local before
  before=$(cksum "$(layout_file)")
  run_install uninstall
  assert_status 0
  [ "$(cksum "$(layout_file)")" = "$before" ] || fail "expected the layout to be untouched"
  assert_missing "$(clone_dir)"
}

test_uninstall_works_without_a_layout_clone_or_keys_json() {
  installed_home
  rm "$(layout_file)" "$(keys_file)"
  run_install uninstall
  assert_status 0
  assert_missing "$(clone_dir)"
  assert_missing "$(branches_dir)"
  assert_no_note
}

test_uninstall_rolls_back_when_the_final_status_fails() {
  installed_home
  local before
  before=$(snapshot)
  STUB_FAIL_STATUS_AT=2 run_install uninstall # 1: pre-flight, 2: the status at the end
  assert_nonzero
  assert_out "status"
  assert_out "rolling back"
  [ "$(snapshot)" = "$before" ] || fail "expected the home to be exactly as before the run"
  assert_installed
  assert_shown my-layout
  assert_no_leftover_temp_files
}
