# Tests of how patched files reach the Herdr home, which Herdr watches: a write goes through a hidden
# temporary file next to the target and a rename, so Herdr never loads a half-written mod or layout.
# The rename itself is not observable at the command line; what is: no temporary file is ever left
# behind, whether the run succeeds, fails and rolls back, or is interrupted.

test_install_and_uninstall_leave_no_temporary_file_behind() {
  new_home
  run_install install
  assert_status 0
  assert_no_leftover_temp_files
  run_install uninstall
  assert_status 0
  assert_no_leftover_temp_files
}

test_a_rolled_back_install_leaves_no_temporary_file_behind() {
  new_home
  hand_clone_mod
  hand_clone_layout
  STUB_FAIL_CHECK=1 run_install install # patched in place, then undone from the backups
  assert_nonzero
  assert_no_leftover_temp_files
}

test_an_interrupted_install_leaves_no_temporary_file_behind() {
  new_home
  STUB_SIGNAL_ON=layout.clone run_install install
  assert_nonzero
  assert_no_leftover_temp_files
}
