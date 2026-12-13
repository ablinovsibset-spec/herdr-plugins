# Tests of an interrupt (the stub sends SIGTERM to the script, like Ctrl-C or a kill) in the middle of a
# run: the script must roll back everything it had changed, so Herdr keeps working on the last working
# version. The injection points cover every Herdr call of every mode.

assert_interrupted() {
  assert_nonzero
  assert_out "interrupted"
  assert_out "rolling back"
  [ "$(snapshot)" = "$1" ] || fail "expected the home to be exactly as before the run"
  assert_no_leftover_temp_files
}

# --- install -----------------------------------------------------------------------------------

test_install_rolls_back_when_interrupted_right_after_the_mod_clone() {
  new_home
  local before
  before=$(snapshot)
  STUB_SIGNAL_ON=mod.clone run_install install
  assert_interrupted "$before"
  assert_missing "$(clone_dir)"
  assert_missing "$(layout_file)"
  assert_keys_unchanged
  assert_shown main
}

test_install_rolls_back_when_interrupted_right_after_the_layout_clone() {
  new_home
  local before
  before=$(snapshot)
  STUB_SIGNAL_ON=layout.clone run_install install # the mod clone was created earlier in this run
  assert_interrupted "$before"
  assert_missing "$(clone_dir)"
  assert_missing "$(layout_file)"
  assert_keys_unchanged
  assert_shown main # layout.clone had shown the clone: the rollback shows main again
}

test_install_rolls_back_when_interrupted_after_everything_was_written() {
  # The check runs with the clone, its helpers and the layout all in place.
  new_home
  local before
  before=$(snapshot)
  STUB_SIGNAL_ON=check run_install install
  assert_interrupted "$before"
  assert_missing "$(clone_dir)"
  assert_missing "$(layout_file)"
  assert_keys_unchanged
  assert_shown main
}

test_install_rolls_back_when_interrupted_at_the_final_status() {
  new_home
  local before
  before=$(snapshot)
  STUB_SIGNAL_ON=status STUB_SIGNAL_AT=2 run_install install
  assert_interrupted "$before"
  assert_missing "$(clone_dir)"
  assert_keys_unchanged
  assert_shown main
}

test_install_rolls_back_when_interrupted_while_showing_the_layout_after_a_repair() {
  new_home
  run_install install
  assert_status 0
  rm -rf "$(clone_dir)"
  stub_show main
  local before
  before=$(snapshot)
  STUB_SIGNAL_ON=layout.switch run_install install
  assert_interrupted "$before"
  assert_missing "$(clone_dir)" # re-created this run, removed again
  assert_shown main
}

# --- sheet-side install ------------------------------------------------------------------------

test_install_sheet_side_rolls_back_when_interrupted_right_after_the_mod_clone() {
  new_sheet_home
  local before
  before=$(snapshot)
  STUB_SIGNAL_ON=mod.clone run_install install
  assert_interrupted "$before"
  assert_missing "$(sheet_clone_dir)"
  assert_missing "$(layout_file)"
  assert_keys_unchanged
  assert_shown main
}

test_install_sheet_side_rolls_back_when_interrupted_right_after_the_layout_clone() {
  new_sheet_home
  local before
  before=$(snapshot)
  STUB_SIGNAL_ON=layout.clone run_install install # the sheet-side clone was created earlier this run
  assert_interrupted "$before"
  assert_missing "$(sheet_clone_dir)"
  assert_missing "$(layout_file)"
  assert_keys_unchanged
  assert_shown main # layout.clone had shown the clone: the rollback shows main again
}

# --- refresh -----------------------------------------------------------------------------------

test_refresh_rolls_back_when_interrupted_while_recloning() {
  installed_home
  local before
  before=$(snapshot)
  STUB_SIGNAL_ON=mod.clone run_install refresh
  assert_interrupted "$before"
  assert_patched_clone # the previous clone, restored from its mods-old stash
  assert_nothing_stashed
  assert_shown my-layout
}

test_refresh_rolls_back_when_interrupted_at_check() {
  installed_home
  printf '\n// added by a Herdr update\n' >> "$HERDR_APP_HOME/mods/spaces/main.js"
  local before
  before=$(snapshot)
  STUB_SIGNAL_ON=check run_install refresh
  assert_interrupted "$before"
  assert_patched_clone
  assert_nothing_stashed
}

test_refresh_rolls_back_when_interrupted_at_the_final_status() {
  installed_home
  local before
  before=$(snapshot)
  STUB_SIGNAL_ON=status STUB_SIGNAL_AT=2 run_install refresh
  assert_interrupted "$before"
  assert_patched_clone
  assert_nothing_stashed
}

test_refresh_sheet_side_rolls_back_when_interrupted_while_recloning() {
  new_sheet_home
  run_install install
  assert_status 0
  local before
  before=$(snapshot)
  STUB_SIGNAL_ON=mod.clone run_install refresh
  assert_interrupted "$before"
  assert_patched_sheet_clone
  assert_nothing_stashed
  assert_shown my-layout
}

# --- uninstall ---------------------------------------------------------------------------------

test_uninstall_rolls_back_when_interrupted_at_the_final_status() {
  # The layout, the mod folder and the note were already undone: all of it comes back.
  new_home
  with_files_drag_layout
  run_install install
  assert_status 0
  local before
  before=$(snapshot)
  STUB_SIGNAL_ON=status STUB_SIGNAL_AT=2 run_install uninstall
  assert_interrupted "$before"
  assert_installed
  assert_exists "$HERDR_APP_HOME/mods/my-files/main.js"
  assert_shown my-layout
}
