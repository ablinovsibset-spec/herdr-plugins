# Tests of the hotkey binding in keys.json: written when the chord is free, never over a foreign binding,
# as the last entry of "global", with the rest of the file byte-identical.

# assert_plugin_files: the four file pieces of the plugin are in place (the hotkey and the note aside).
assert_plugin_files() {
  assert_patched_clone
  assert_clone_helpers
  assert_branches_mod
  assert_patched_layout
}

# assert_keys_untouched BEFORE: keys.json still has the checksum it had before the run.
assert_keys_untouched() { [ "$(cksum < "$(keys_file)")" = "$1" ] || fail "expected keys.json to be untouched"; }
keys_checksum() { cksum < "$(keys_file)"; }

test_install_writes_the_hotkey_when_the_chord_is_free() {
  new_home
  run_install install
  assert_status 0
  assert_keys_binding
  assert_stdout "bound cmd-shift-g to mod.open:branches"
}

test_install_skips_the_hotkey_when_a_global_binding_has_the_chord() {
  new_home
  keys_bind global "app.settings"
  local before
  before=$(keys_checksum)
  run_install install
  assert_status 0
  assert_keys_untouched "$before"
  assert_out 'cmd-shift-g is taken (bound to app.settings); add "cmd-shift-g": "mod.open:branches" to keys.json yourself'
  assert_no_out "bound cmd-shift-g"
  # The rest of the plugin is installed regardless: the popup opens by click and from the palette.
  assert_plugin_files
  assert_missing "$HERDR_APP_HOME/keys.json.error"
}

test_install_skips_the_hotkey_when_a_terminal_binding_has_the_chord() {
  # A terminal binding shadows the global one whenever a terminal has focus: the chord is not free.
  new_home
  keys_bind terminal "terminal.copy"
  local before
  before=$(keys_checksum)
  run_install install
  assert_status 0
  assert_keys_untouched "$before"
  assert_out 'cmd-shift-g is taken (bound to terminal.copy); add "cmd-shift-g": "mod.open:branches" to keys.json yourself'
  assert_no_out "bound cmd-shift-g"
  assert_plugin_files
}

test_install_leaves_the_hotkey_alone_when_it_already_opens_branches() {
  new_home
  keys_bind global "mod.open:branches"
  local before
  before=$(keys_checksum)
  run_install install
  assert_status 0
  assert_keys_untouched "$before"
  assert_no_out "bound cmd-shift-g"
  assert_no_out "taken"
  assert_plugin_files
}

test_install_leaves_keys_alone_when_another_chord_already_opens_branches() {
  # A person may have bound another chord to the popup by hand: nothing to add.
  new_home
  KEYS_ACTION="mod.open:branches" awk '
    function out(s) { if (n++) printf "\n"; printf "%s", s }
    { out($0); if ($0 == "  \"global\": {") out("    \"cmd-alt-g\": \"" ENVIRON["KEYS_ACTION"] "\",") }' "$(keys_file)" > "$TEST_ROOT/keys.json" \
    && mv "$TEST_ROOT/keys.json" "$(keys_file)"
  assert_line_count "$(keys_file)" '"cmd-alt-g": "mod.open:branches"' 1
  local before
  before=$(keys_checksum)
  run_install install
  assert_status 0
  assert_keys_untouched "$before"
  assert_no_out "bound cmd-shift-g"
  assert_plugin_files
}

# keys_with_empty_global FORM: the home's keys.json with an empty "global" object (FORM oneline:
# "global": {} on one line; FORM split: the braces on separate lines), then a "terminal" section.
keys_with_empty_global() {
  if [ "$1" = oneline ]; then
    printf '{\n  "global": {},\n  "terminal": {\n    "cmd-f": "terminal.search"\n  }\n}' > "$(keys_file)"
  else
    printf '{\n  "global": {\n  },\n  "terminal": {\n    "cmd-f": "terminal.search"\n  }\n}' > "$(keys_file)"
  fi
}

test_install_writes_the_hotkey_into_an_empty_global_section_on_one_line() {
  new_home
  keys_with_empty_global oneline
  run_install install
  assert_status 0
  printf '{\n  "global": {\n    "cmd-shift-g": "mod.open:branches"\n  },\n  "terminal": {\n    "cmd-f": "terminal.search"\n  }\n}' > "$TEST_ROOT/expected.json"
  assert_same_file "$(keys_file)" "$TEST_ROOT/expected.json"
  assert_json_balanced "$(keys_file)"
  assert_missing "$HERDR_APP_HOME/keys.json.error"
}

test_install_writes_the_hotkey_into_an_empty_global_section_split_over_lines() {
  new_home
  keys_with_empty_global split
  run_install install
  assert_status 0
  printf '{\n  "global": {\n    "cmd-shift-g": "mod.open:branches"\n  },\n  "terminal": {\n    "cmd-f": "terminal.search"\n  }\n}' > "$TEST_ROOT/expected.json"
  assert_same_file "$(keys_file)" "$TEST_ROOT/expected.json"
  assert_json_balanced "$(keys_file)"
}

test_install_skips_the_hotkey_when_keys_json_does_not_exist() {
  # No file to edit: nothing is created behind the user's back (Herdr ships one; a missing one is odd).
  new_home
  rm "$(keys_file)"
  run_install install
  assert_status 0
  assert_missing "$(keys_file)"
  assert_out "keys.json does not exist, the hotkey is skipped"
  assert_out 'add "cmd-shift-g": "mod.open:branches"'
  assert_plugin_files
}

test_install_skips_the_hotkey_when_keys_json_is_not_in_the_shape_it_edits() {
  # A keys.json written as one line of JSON: the line-based edit stays away from it.
  new_home
  printf '{"global": {"cmd-q": "app.quit"}, "terminal": {}}' > "$(keys_file)"
  local before
  before=$(keys_checksum)
  run_install install
  assert_status 0
  assert_keys_untouched "$before"
  assert_out "cannot find the \"global\" section"
  assert_out "the hotkey is skipped"
  assert_out 'add "cmd-shift-g": "mod.open:branches"'
  assert_plugin_files
}

test_install_rolls_back_when_herdr_rejects_keys_json() {
  # Herdr keeps the last good version of keys.json and says why next to it: the binding is undone with
  # everything else this run did, and the person is told how to bind by hand.
  new_home
  local before
  before=$(snapshot)
  STUB_KEYS_ERROR=1 run_install install
  assert_nonzero
  assert_out "Herdr rejected keys.json"
  assert_out 'add "cmd-shift-g": "mod.open:branches" to it yourself'
  assert_out "rolling back"
  assert_keys_unchanged
  assert_missing "$(clone_dir)"
  assert_missing "$(branches_dir)"
  assert_missing "$(layout_file)"
  assert_shown main
  assert_no_leftover_temp_files
}
