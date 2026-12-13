# Tests of how edited files reach the Herdr home, which Herdr watches: a write goes through a hidden
# temporary file (or folder) next to the target and a rename, so Herdr never loads a half-written mod,
# layout or keys file. The rename itself is not observable at the command line; what is: no temporary
# file is ever left behind, whether the run succeeds, fails and rolls back, or is interrupted.

test_install_leaves_no_temporary_file_behind() {
  new_home
  run_install install # clones created, then everything written
  assert_status 0
  assert_no_leftover_temp_files
  run_install uninstall # the clone set aside, then deleted for real
  assert_status 0
  assert_no_leftover_temp_files
  # Nothing hidden stays in mods/ either (Herdr scans it).
  local hidden
  hidden=$(find "$HERDR_APP_HOME/mods" "$HERDR_APP_HOME/layouts" -name '.*' -not -name '.' -not -name '..' 2>/dev/null)
  [ -z "$hidden" ] || fail "expected no hidden file in mods/ or layouts/, found: $hidden"
}

test_install_sheet_side_and_refresh_leave_no_temporary_file_behind() {
  # The sheet-side world walks the same writes (the sequence edit of the layout, the clone's
  # main.js, the overlay, the binding), and refresh moves clones through mods-old/ — none of it
  # may leave a hidden name anywhere Herdr looks.
  new_sheet_home
  run_install install
  assert_status 0
  run_install refresh
  assert_status 0
  run_install uninstall
  assert_status 0
  assert_no_leftover_temp_files
  local hidden
  hidden=$(find "$HERDR_APP_HOME/mods" "$HERDR_APP_HOME/layouts" -name '.*' -not -name '.' -not -name '..' 2>/dev/null)
  [ -z "$hidden" ] || fail "expected no hidden file in mods/ or layouts/, found: $hidden"
  # The refresh stash is not a leftover: it lives under mods-old/, outside mods/ and layouts/.
  stash_path my-sheet-side > /dev/null
}

test_a_failing_write_leaves_no_partial_file_and_no_temporary_file() {
  # The clone's folder takes no new file: the first helper cannot be written at all.
  new_home
  hand_clone_mod
  chmod 555 "$(clone_dir)"
  local before
  before=$(snapshot)
  run_install install
  assert_nonzero
  assert_out "could not write $(clone_dir)/space-folder.js"
  [ "$(snapshot)" = "$before" ] || fail "expected the home to be exactly as before the run"
  assert_same_file "$(clone_dir)/main.js" "$FIXTURES/spaces-main.js"
  chmod 755 "$(clone_dir)"
  assert_no_leftover_temp_files
  assert_missing "$(layout_file)"
  assert_keys_unchanged
}

test_rollback_leaves_no_temporary_file_behind() {
  new_home
  hand_clone_mod
  hand_clone_layout
  STUB_FAIL_CHECK=1 run_install install # everything patched in place, then undone from the backups
  assert_nonzero
  assert_no_leftover_temp_files
  assert_same_file "$(clone_dir)/main.js" "$FIXTURES/spaces-main.js"
  assert_keys_unchanged
}

test_the_hidden_names_the_script_uses_are_ignored_by_the_stub_check() {
  # Belongs with the stub, but the contract is the plugin's: a mod folder is only ever seen whole.
  new_home
  run_install install
  assert_status 0
  assert_stdout "check passed: $(clone_dir)"
}
