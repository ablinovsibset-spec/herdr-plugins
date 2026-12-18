# Tests of an interrupt (the stub sends SIGTERM to the script, like Ctrl-C or a kill) in the middle of
# a run: the script must roll back everything it had changed, so Herdr keeps working on the last
# working version.

test_install_rolls_back_when_interrupted_while_cloning() {
  new_home
  local before
  before=$(snapshot)
  STUB_SIGNAL_ON=layout.clone run_install install # the mod clone was created earlier in this run
  assert_nonzero
  assert_out "interrupted"
  [ "$(snapshot)" = "$before" ] || fail "expected the home to be exactly as before the run"
  assert_missing "$(clone_dir)"
  assert_missing "$(layout_file)"
  assert_shown main
}

test_install_rolls_back_when_interrupted_at_the_first_clone() {
  new_home
  local before
  before=$(snapshot)
  STUB_SIGNAL_ON=mod.clone run_install install
  assert_nonzero
  assert_out "interrupted"
  [ "$(snapshot)" = "$before" ] || fail "expected the home to be exactly as before the run"
  assert_missing "$(clone_dir)"
  assert_shown main
}

test_install_rolls_back_when_interrupted_after_patching_in_place() {
  new_home
  hand_clone_mod
  hand_clone_layout
  local before
  before=$(snapshot)
  STUB_SIGNAL_ON=check run_install install # both clones were just patched in place
  assert_nonzero
  assert_out "interrupted"
  [ "$(snapshot)" = "$before" ] || fail "expected the home to be exactly as before the run"
  assert_no_leftover_temp_files
  assert_shown my-layout # layout.clone already showed the clone; the rollback does not switch
}

test_install_rolls_back_when_interrupted_beside_files_drag() {
  new_home
  with_files_drag_patch
  local before
  before=$(snapshot)
  STUB_SIGNAL_ON=check run_install install
  assert_nonzero
  assert_out "interrupted"
  [ "$(snapshot)" = "$before" ] || fail "expected the home to be exactly as before the run"
  assert_drag_intact
  assert_no_leftover_temp_files
}
