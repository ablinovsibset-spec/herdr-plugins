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

# assert_uninstall_rolls_back_when_interrupted_at SIGNAL_ON: an installed home with the engine
# folder in place, `uninstall` interrupted by SIGTERM at a Herdr status call — the only command
# uninstall runs, twice: SIGNAL_ON "status" is the pre-flight, "status@2" the final verification,
# after every write. The home is exactly as before the run, and nothing is left set aside.
assert_uninstall_rolls_back_when_interrupted_at() {
  new_home
  run_install install
  assert_status 0
  mkdir -p "$(engine_dir)/engine" # the engine folder install downloaded
  stub_log_clear # the status calls are counted per run: the pre-flight is the first, the verification the second
  local before
  before=$(snapshot)
  STUB_SIGNAL_ON="$1" run_install uninstall
  assert_nonzero
  assert_out "interrupted"
  [ "$(snapshot)" = "$before" ] || fail "expected the home to be exactly as before the run"
  assert_exists "$(clone_dir)/main.js"
  assert_exists "$(engine_dir)/engine"
  assert_line_count "$(layout_file)" '"mod": "my-files"' 1 # the Files block points at the clone again
  assert_note_once
  assert_no_aside
  assert_no_engine_aside
  assert_nothing_stashed
  assert_no_leftover_temp_files
}

test_uninstall_rolls_back_when_interrupted_at_the_pre_flight_status() {
  # Nothing is written before the pre-flight; the interrupt still ends the run as a failure.
  assert_uninstall_rolls_back_when_interrupted_at status
}

test_uninstall_rolls_back_when_interrupted_at_the_final_status() {
  # After every write — the Files block reverted, the clone and the engine folder set aside, the
  # note removed — the interrupt puts each of them back.
  assert_uninstall_rolls_back_when_interrupted_at 'status@2'
}
