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

test_uninstall_returns_the_spaces_block_the_clone_the_overlay_and_the_note() {
  uninstall_home
  local files_drag_block files_drag_mod
  files_drag_block=$(files_drag_note_text)
  files_drag_mod=$(cksum "$HERDR_APP_HOME/mods/my-files/main.js")
  run_install uninstall
  assert_status 0
  assert_stdout "uninstalled"

  # The spaces block of my-layout points at the stock mod again; the Files block still at my-files.
  assert_line_count "$(layout_file)" '"mod": "spaces"' 1
  assert_line_count "$(layout_file)" '"mod": "my-spaces"' 0
  assert_line_count "$(layout_file)" '"mod": "my-files"' 1
  assert_line_count "$(layout_file)" '"id": "spaces"' 1
  # The mod clone and the overlay mod are gone; the stock mod and the keys stay.
  assert_missing "$(clone_dir)"
  assert_missing "$(overlay_dir)"
  assert_exists "$HERDR_APP_HOME/mods/spaces/main.js"
  # The cmd-n binding is the stock one again, byte for byte: install remembered what it replaced.
  assert_keys_unchanged
  assert_out "cmd-n"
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

test_uninstall_leaves_a_layout_whose_spaces_block_was_changed_by_hand() {
  installed_home
  sed 's/"mod": "my-spaces"/"mod": "my-spaces2"/' "$(layout_file)" > "$TEST_ROOT/layout.json" && mv "$TEST_ROOT/layout.json" "$(layout_file)"
  local before
  before=$(cksum "$(layout_file)")
  run_install uninstall
  assert_status 0
  [ "$(cksum "$(layout_file)")" = "$before" ] || fail "expected the layout to be untouched"
  assert_missing "$(clone_dir)"
}

test_uninstall_restores_the_absence_of_cmd_n_exactly() {
  # The chord was unbound before the install (its line absent from keys.json): uninstall removes
  # the binding again, and the file is the pre-install one byte for byte.
  new_home
  keys_cmd_n_absent
  run_install install
  assert_status 0
  run_install uninstall
  assert_status 0
  grep -vF -- "$KEYS_STOCK_LINE" "$FIXTURES/keys.json" > "$TEST_ROOT/keys-expected.json"
  assert_same_file "$TEST_ROOT/keys-expected.json" "$(keys_file)"
  assert_line_count "$(keys_file)" '"cmd-n"' 0
  assert_out "cmd-n"
}

test_uninstall_leaves_a_hand_rewritten_cmd_n_binding_alone() {
  # The person rebound cmd-n after the install: their binding wins, with a message.
  installed_home
  keys_cmd_n_custom "app.settings"
  run_install uninstall
  assert_status 0
  assert_line_count "$(keys_file)" '"cmd-n": "app.settings"' 1
  assert_out 'cmd-n is bound to app.settings, not to this plugin'
  assert_missing "$(overlay_dir)"
}

test_uninstall_removes_another_chord_bound_to_the_plugin() {
  # A hand-added chord that opens the plugin's mod would dangle once the mod is gone: it is removed,
  # while the cmd-n line itself is restored to the stock command.
  installed_home
  keys_add_other_chord_ours
  run_install uninstall
  assert_status 0
  assert_line_count "$(keys_file)" '"cmd-alt-n"' 0
  assert_keys_unchanged
}

test_uninstall_restores_the_application_default_when_the_note_lost_the_previous_value() {
  # The note (the only memory of what cmd-n was) was re-created or trimmed by hand: the override
  # condition still narrows the previous state to absent or the stock command, and the stock command
  # is the safe one to restore — with a message saying what happened.
  installed_home
  grep -vF -- "cmd-n-previous" "$(notes_file)" > "$TEST_ROOT/notes.json" && mv "$TEST_ROOT/notes.json" "$(notes_file)"
  run_install uninstall
  assert_status 0
  assert_keys_unchanged
  assert_out "does not say"
  assert_missing "$(overlay_dir)"
}

test_uninstall_says_what_it_left_shown_when_the_note_lost_the_creation_marker() {
  # The layout twin of the keys fallback above: the note lost its creation marker (re-created or
  # trimmed by hand), so uninstall cannot prove it owns the shown layout — it never switches away
  # from one it cannot prove it created, and it says so, naming the layout and the manual remedy,
  # instead of leaving the app on my-layout in silence.
  new_home
  run_install install
  assert_status 0
  grep -vF -- "created my-layout from" "$(notes_file)" > "$TEST_ROOT/notes.json" && mv "$TEST_ROOT/notes.json" "$(notes_file)"
  assert_line_count "$(notes_file)" 'created my-layout from' 0
  run_install uninstall
  assert_status 0
  # The reference, the folders and the note are still returned as always.
  assert_line_count "$(layout_file)" '"mod": "spaces"' 1
  assert_missing "$(clone_dir)"
  assert_missing "$(overlay_dir)"
  assert_no_note
  assert_keys_unchanged
  # The shown layout is left alone — with the message, not in silence.
  assert_shown my-layout
  assert_stub_calls 'do layout.switch' 0
  assert_out "does not record"
  assert_out "my-layout"
  assert_out 'layout.switch'
  assert_stdout "uninstalled"
}

test_uninstall_works_without_a_keys_json() {
  installed_home
  rm "$(keys_file)"
  run_install uninstall
  assert_status 0
  assert_missing "$(overlay_dir)"
  assert_missing "$(keys_file)"
}

test_uninstall_works_without_a_layout_clone() {
  installed_home
  rm "$(layout_file)"
  run_install uninstall
  assert_status 0
  assert_missing "$(clone_dir)"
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
