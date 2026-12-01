# Tests of how patched files reach the Herdr home, which Herdr watches: a write goes through a hidden
# temporary file next to the target and a rename, so Herdr never loads a half-written mod or layout.
# The rename itself is not observable at the command line; what is: no temporary file is ever left behind,
# whether the run succeeds, fails and rolls back, or is interrupted.

assert_no_leftover_temp_files() {
  local found
  found=$(find "$HERDR_APP_HOME/mods" "$HERDR_APP_HOME/layouts" "$HERDR_APP_HOME/mods-old" -name '.*tmp' 2>/dev/null)
  [ -z "$found" ] || fail "expected no temporary file left in the Herdr home, found: $found"
}

test_install_and_refresh_leave_no_temporary_file_behind() {
  new_home
  run_install install # clones created, then patched
  assert_status 0
  assert_no_leftover_temp_files
  run_install refresh # re-created, then patched
  assert_status 0
  assert_no_leftover_temp_files
}

test_rollback_leaves_no_temporary_file_behind() {
  new_home
  hand_clone_mod
  hand_clone_layout
  STUB_FAIL_CHECK=1 run_install install # patched in place, then undone from the backups
  assert_nonzero
  assert_no_leftover_temp_files
}
