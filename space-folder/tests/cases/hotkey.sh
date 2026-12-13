# Tests of the cmd-n binding in keys.json: the chord is overridden when it is the stock command (the
# application default) or absent — the deliberate deviation from branch-switch's "only write free
# chords" rule, because cmd-n is THE new-space hotkey and must match the patched "+" — and never when
# a person holds a custom binding there. The previous state is remembered in the agent note, so
# uninstall restores it exactly. A keys.json Herdr rejects (either error-file name) rolls the whole
# run back.

test_install_binds_cmd_n_when_it_is_the_stock_command() {
  new_home
  run_install install
  assert_status 0
  assert_keys_cmd_n_ours
  assert_stdout "bound cmd-n to mod.open:space-folder"
}

test_install_binds_cmd_n_when_the_chord_is_absent() {
  # The app reports an absent chord as unbound (no hidden default behind the file): the plugin still
  # takes it, and remembers that uninstall must remove the line again.
  new_home
  keys_cmd_n_absent
  run_install install
  assert_status 0
  assert_keys_cmd_n_ours_added
  assert_stdout "bound cmd-n to mod.open:space-folder"
  assert_stdout "cmd-n was absent"
}

test_install_leaves_a_custom_cmd_n_binding_alone_with_a_warning() {
  new_home
  keys_cmd_n_custom "app.settings"
  local before
  before=$(keys_checksum)
  run_install install
  assert_status 0
  assert_keys_untouched "$before"
  assert_out 'cmd-n is bound to app.settings, not to the stock space.new: left alone'
  assert_no_stdout "bound cmd-n"
  # The rest of the plugin is installed regardless: the overlay is there, only unbound.
  assert_overlay_mod
  assert_patched_layout
  assert_missing "$HERDR_APP_HOME/keys.error"
}

test_install_leaves_an_object_form_cmd_n_binding_alone() {
  # The object form is always a deliberate hand edit, even when it spells the stock command.
  new_home
  keys_cmd_n_object_form
  local before
  before=$(keys_checksum)
  run_install install
  assert_status 0
  assert_keys_untouched "$before"
  assert_out "left alone"
  assert_overlay_mod
}

test_install_leaves_a_terminal_section_cmd_n_binding_alone() {
  # A binding in the terminal section shadows the global one whenever a terminal has the keyboard:
  # the decision reads every cmd-n line of every section, so the shadowing custom binding is seen
  # even though the first (global) line is the stock command. The chord is left alone, and the
  # warning says what is bound where instead of naming only the first line.
  new_home
  keys_cmd_n_in_terminal "terminal.copy"
  local before
  before=$(keys_checksum)
  run_install install
  assert_status 0
  assert_keys_untouched "$before"
  assert_out "left alone"
  assert_out "more than one section"
  assert_out "terminal.copy"
  assert_no_stdout "bound cmd-n"
  assert_overlay_mod
}

test_install_leaves_a_shadowed_own_binding_alone_when_a_terminal_section_binds_cmd_n() {
  # This plugin's global binding with a person's terminal-section one on top: the custom line
  # shadows ours wherever a terminal has the keyboard, so a re-run must not report the chord as
  # plain ours — the multi-binding is seen, keys.json is not touched, the warning says both lines.
  new_home
  run_install install
  assert_status 0
  keys_cmd_n_in_terminal "terminal.copy"
  local before
  before=$(keys_checksum)
  run_install
  assert_status 0
  assert_keys_untouched "$before"
  assert_stdout "already installed"
  assert_out "more than one section"
  assert_out "terminal.copy"
  assert_no_stdout "bound cmd-n"
}

test_install_leaves_an_all_stock_multi_bound_chord_alone() {
  # The app itself writes exactly one cmd-n line; two stock lines (global + terminal) are a hand
  # arrangement. The rule proves the chord free only when it is absent or has exactly one binding,
  # so this too is left alone, with a warning — never overridden.
  new_home
  keys_cmd_n_in_terminal "space.new"
  local before
  before=$(keys_checksum)
  run_install install
  assert_status 0
  assert_keys_untouched "$before"
  assert_out "more than one section"
  assert_out "left alone"
  assert_no_stdout "bound cmd-n"
  assert_overlay_mod
}

test_install_leaves_the_binding_alone_when_cmd_n_already_opens_the_overlay() {
  # Already ours: a re-run finds everything in place and writes nothing (the re-run snapshot test
  # covers the file tree; here the message must not claim a write either).
  new_home
  run_install install
  assert_status 0
  run_install
  assert_status 0
  assert_stdout "already installed"
  assert_no_stdout "bound cmd-n"
  assert_keys_cmd_n_ours
}

test_install_skips_cmd_n_when_keys_json_does_not_exist() {
  new_home
  rm "$(keys_file)"
  run_install install
  assert_status 0
  assert_missing "$(keys_file)"
  assert_out "cmd-n is skipped"
  assert_out 'add "cmd-n": "mod.open:space-folder"'
  assert_overlay_mod
  assert_patched_layout
}

test_install_skips_cmd_n_when_keys_json_is_not_in_the_shape_it_edits() {
  # A keys.json written as one line of JSON: the line-based edit stays away from it.
  new_home
  printf '{"global": {"cmd-n": "space.new", "cmd-q": "app.quit"}, "terminal": {}}' > "$(keys_file)"
  local before
  before=$(keys_checksum)
  run_install install
  assert_status 0
  assert_keys_untouched "$before"
  assert_out "cmd-n"
  assert_out "is skipped"
  assert_out 'add "cmd-n": "mod.open:space-folder"'
  assert_overlay_mod
}

test_install_binds_cmd_n_into_an_empty_global_section_on_one_line() {
  # The chord is absent and "global" is an empty object on a single line: the binding opens it up.
  new_home
  keys_cmd_n_absent
  printf '{\n  "global": {},\n  "terminal": {\n    "cmd-f": "terminal.search"\n  }\n}' > "$(keys_file)"
  run_install install
  assert_status 0
  printf '{\n  "global": {\n    "cmd-n": "mod.open:space-folder"\n  },\n  "terminal": {\n    "cmd-f": "terminal.search"\n  }\n}' > "$TEST_ROOT/expected.json"
  assert_same_file "$(keys_file)" "$TEST_ROOT/expected.json"
  assert_json_balanced "$(keys_file)"
  assert_missing "$HERDR_APP_HOME/keys.error"
}

test_install_records_the_previous_cmd_n_binding_in_the_agent_note() {
  # What uninstall restores must be exactly what was there: the note carries it as a marked line.
  new_home
  run_install install
  assert_status 0
  assert_line_count "$(notes_file)" "$KEYS_NOTE_LINE_STOCK" 1

  new_home
  keys_cmd_n_absent
  run_install install
  assert_status 0
  assert_line_count "$(notes_file)" "$KEYS_NOTE_LINE_ABSENT" 1
}

test_install_rebinds_cmd_n_and_keeps_the_note_truthful_after_a_hand_rollback() {
  # The user restored the stock binding by hand: the repair overrides again, and the note still says
  # what uninstall must restore.
  new_home
  run_install install
  assert_status 0
  keys_cmd_n_custom "space.new"
  run_install install
  assert_status 0
  assert_keys_cmd_n_ours
  assert_stdout "bound cmd-n"
  assert_line_count "$(notes_file)" "$KEYS_NOTE_LINE_STOCK" 1
  assert_line_count "$(notes_file)" "$KEYS_NOTE_LINE_ABSENT" 0
}

test_install_rebinds_cmd_n_and_remembers_absence_after_the_user_removed_the_line() {
  new_home
  run_install install
  assert_status 0
  keys_remove_ours
  run_install install
  assert_status 0
  assert_keys_cmd_n_ours_added
  assert_line_count "$(notes_file)" "$KEYS_NOTE_LINE_ABSENT" 1
  assert_line_count "$(notes_file)" "$KEYS_NOTE_LINE_STOCK" 0
}

test_install_restores_a_lost_cmd_n_binding_without_touching_the_shown_layout() {
  # The binding is the plugin's other own artifact: losing it (the user rolled keys.json back by
  # hand) is repaired like the overlay — and, like the overlay repair, leaves the shown layout
  # alone: the stock layout the user switched to is a choice, not residue to undo.
  new_home
  run_install install
  assert_status 0
  keys_remove_ours
  stub_show main
  local layout_before
  layout_before=$(cksum "$(layout_file)")
  run_install install
  assert_status 0
  assert_keys_cmd_n_ours_added
  [ "$(cksum "$(layout_file)")" = "$layout_before" ] || fail "expected the layout clone to be left alone"
  assert_shown main
  assert_no_stdout "is now shown"
  assert_stub_calls 'do layout.switch' 0
}

test_install_rolls_back_when_herdr_rejects_keys_json() {
  # Herdr 0.1.20 keeps the last good version and says why in keys.error next to the file: the whole
  # run is undone, and the person is told how to bind by hand.
  new_home
  local before
  before=$(snapshot)
  STUB_KEYS_ERROR=1 run_install install
  assert_nonzero
  assert_out "Herdr rejected keys.json"
  assert_out 'add "cmd-n": "mod.open:space-folder"'
  assert_out "rolling back"
  assert_keys_unchanged
  assert_missing "$(clone_dir)"
  assert_missing "$(overlay_dir)"
  assert_missing "$(layout_file)"
  assert_shown main
  assert_no_leftover_temp_files
}

test_install_rolls_back_when_herdr_rejects_keys_json_with_the_0_1_18_error_name() {
  # branch-switch (built for 0.1.18) watched keys.json.error; 0.1.20 writes keys.error. Both names
  # are watched, so the rollback fires on either era of the app.
  new_home
  local before
  before=$(snapshot)
  STUB_KEYS_ERROR=1 STUB_KEYS_ERROR_FILE=keys.json.error run_install install
  assert_nonzero
  assert_out "Herdr rejected keys.json"
  assert_rolled_back "$before"
  assert_keys_unchanged
  assert_missing "$(overlay_dir)"
}
