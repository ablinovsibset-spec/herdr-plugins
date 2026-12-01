# Tests of `install.sh install` on a stock home, and on one that files-drag already shares with it.

test_install_from_scratch_creates_the_patched_status_bar_clone_and_the_branches_mod() {
  new_home
  run_install install
  assert_status 0

  # The status-bar clone: Herdr's own clone (provenance recorded, main.js byte-identical to the stock
  # one before the edit) with the plugin's edit applied, byte for byte.
  assert_patched_clone
  assert_line_count "$(clone_dir)/mod.json" '"cloned_from"' 1
  grep -qF '"name": "workspace-status"' "$(clone_dir)/mod.json" || fail "expected the clone to record what it was cloned from"
  # The helper and the shared modules the clone imports as ./name.js, as the plugin ships them.
  assert_clone_helpers
  # The branches mod: the plugin's own four files.
  assert_branches_mod

  # The layout clone: the status block points at the clone and keeps its id; provenance recorded; the
  # Files block (files-drag's) is untouched.
  assert_patched_layout
  assert_line_count "$(layout_file)" '"cloned_from"' 1
  assert_line_count "$(layout_file)" '"mod": "files"' 1

  # The stock files are byte-identical.
  assert_stock_untouched

  # Herdr did the cloning: the status-bar mod first, then the layout (the clone's main.js is what gets
  # patched, so it must exist before anything else).
  assert_stub_calls 'do mod.clone {"name":"workspace-status","as":"my-workspace-status"}' 1
  assert_stub_calls 'do layout.clone {"name":"main","as":"my-layout"}' 1
  local mod_line layout_line
  mod_line=$(stub_log | grep -nF 'do mod.clone' | cut -d: -f1)
  layout_line=$(stub_log | grep -nF 'do layout.clone' | cut -d: -f1)
  [ "$mod_line" -lt "$layout_line" ] || fail "expected the mod clone before the layout clone"
  assert_nothing_stashed
}

test_install_checks_both_mods_shows_the_status_and_ends_on_the_cloned_layout() {
  new_home
  run_install install
  assert_status 0
  # Herdr's own check of both mods (the exit code is what counts; the WARN line on stderr is normal).
  assert_stdout "check passed: $(clone_dir)"
  assert_stdout "check passed: $(branches_dir)"
  assert_stdout '"errors": []'
  assert_stdout '"layout": "my-layout"'
  # layout.clone shows the clone; nothing is left behind in the home.
  assert_shown my-layout
  assert_no_leftover_temp_files
  assert_nothing_stashed
}
