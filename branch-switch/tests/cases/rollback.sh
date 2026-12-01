# Tests of rollback: when Herdr fails midway, the home must be exactly as before the run, in every mode.
# Herdr must keep working on the last working version.

# assert_rolled_back BEFORE: the home is exactly as before the run, with nothing left behind.
assert_rolled_back() {
  assert_out "rolling back"
  [ "$(snapshot)" = "$1" ] || fail "expected the home to be exactly as before the run"
  assert_no_leftover_temp_files
}

test_install_rolls_back_when_the_mod_clone_fails() {
  new_home
  local before
  before=$(snapshot)
  STUB_FAIL_CLONE=mod run_install install
  assert_nonzero
  assert_out "mod.clone"
  assert_rolled_back "$before"
  assert_missing "$(clone_dir)"
  assert_missing "$(layout_file)"
  assert_keys_unchanged
  assert_shown main
}

test_install_rolls_back_when_the_layout_clone_fails_after_the_mod_clone() {
  new_home
  local before
  before=$(snapshot)
  STUB_FAIL_CLONE=layout run_install install
  assert_nonzero
  assert_out "layout.clone"
  assert_rolled_back "$before"
  assert_missing "$(clone_dir)"
  assert_shown main
}

test_install_rolls_back_when_the_check_of_the_status_bar_clone_fails() {
  new_home
  local before
  before=$(snapshot)
  STUB_FAIL_CHECK_MOD=my-workspace-status run_install install
  assert_nonzero
  assert_out "check"
  assert_out "mods/my-workspace-status"
  assert_rolled_back "$before"
  assert_missing "$(clone_dir)"
  assert_missing "$(branches_dir)"
  assert_missing "$(layout_file)"
  assert_missing "$(notes_file)"
  assert_keys_unchanged
  assert_shown main # layout.clone had shown the clone: the rollback shows main again
  assert_stub_calls 'do layout.switch {"name":"main"}' 1
}

test_install_rolls_back_when_the_check_of_the_branches_mod_fails() {
  new_home
  local before
  before=$(snapshot)
  STUB_FAIL_CHECK_MOD=branches run_install install
  assert_nonzero
  assert_out "check"
  assert_out "mods/branches"
  assert_rolled_back "$before"
  assert_missing "$(clone_dir)"
  assert_missing "$(branches_dir)"
  assert_missing "$(layout_file)"
  assert_keys_unchanged
  assert_shown main
}

test_install_rolls_back_when_the_final_status_fails() {
  new_home
  local before
  before=$(snapshot)
  STUB_FAIL_STATUS_AT=2 run_install install # 1: pre-flight, 2: the status after the checks
  assert_nonzero
  assert_out "status"
  assert_rolled_back "$before"
  assert_missing "$(clone_dir)"
  assert_missing "$(layout_file)"
  assert_shown main
}

test_install_rolls_back_when_switching_the_layout_fails() {
  new_home
  hand_clone_layout
  stub_show main
  local layout_before
  layout_before=$(cksum "$(layout_file)")
  local before
  before=$(snapshot)
  STUB_FAIL_SWITCH=1 run_install install
  assert_nonzero
  assert_out "layout.switch"
  assert_rolled_back "$before"
  [ "$(cksum "$(layout_file)")" = "$layout_before" ] || fail "expected the layout clone to be restored unpatched"
  assert_missing "$(clone_dir)" # created this run, removed again
  assert_keys_unchanged
  assert_shown main
}

test_install_rolls_back_a_repair_from_a_read_only_clone_folder() {
  # The write of a helper into the clone cannot even start (its folder takes no new file): nothing is
  # half-written, no temporary file is left, the home is as before.
  new_home
  hand_clone_mod
  chmod 555 "$(clone_dir)"
  local before
  before=$(snapshot)
  run_install install
  assert_nonzero
  assert_out "could not write"
  assert_rolled_back "$before"
  assert_missing "$(clone_dir)/branch-label.js"
  chmod 755 "$(clone_dir)"
  assert_shown main
}

test_refresh_rolls_back_when_the_check_of_the_branches_mod_fails() {
  installed_home
  printf '// changed\n' >> "$(branches_dir)/main.js" # so that refresh replaces it
  local before
  before=$(snapshot)
  STUB_FAIL_CHECK_MOD=branches run_install refresh
  assert_nonzero
  assert_rolled_back "$before"
  assert_nothing_stashed
  assert_patched_clone
}
