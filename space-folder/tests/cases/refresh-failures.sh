# Tests of `install.sh refresh` when it cannot or must not run, and when it fails midway: the working
# clone stays in place, nothing is left under mods-old/.

test_refresh_with_nothing_installed_fails() {
  new_home
  local before
  before=$(snapshot)
  run_install refresh
  assert_nonzero
  assert_out "nothing to refresh"
  assert_out "run install first"
  [ "$(snapshot)" = "$before" ] || fail "expected no file to change"
  assert_missing "$HERDR_APP_HOME/mods-old"
}

test_refresh_refuses_when_a_stock_anchor_is_missing_before_moving_anything() {
  installed_home
  corrupt_stock plus remove # a Herdr update moved the anchor
  local before
  before=$(snapshot)
  run_install refresh
  assert_nonzero
  assert_out "$HERDR_APP_HOME/mods/spaces/main.js"
  assert_out "anchor not found"
  [ "$(snapshot)" = "$before" ] || fail "expected the working clone to be left in place"
  assert_nothing_stashed
  assert_shown my-layout
}

test_refresh_restores_the_old_clone_when_the_reclone_fails() {
  installed_home
  local before
  before=$(snapshot)
  STUB_FAIL_CLONE=mod run_install refresh
  assert_nonzero
  assert_out "mod.clone"
  assert_out "rolling back"
  [ "$(snapshot)" = "$before" ] || fail "expected the old clone back in place and nothing else changed"
  assert_nothing_stashed
  assert_patched_clone
  assert_shown my-layout
  assert_no_leftover_temp_files
}

test_refresh_restores_the_old_clone_when_the_check_fails() {
  installed_home
  printf '\n// added by a Herdr update\n' >> "$HERDR_APP_HOME/mods/spaces/main.js"
  local before
  before=$(snapshot)
  STUB_FAIL_CHECK=1 run_install refresh
  assert_nonzero
  assert_out "check"
  assert_out "rolling back"
  [ "$(snapshot)" = "$before" ] || fail "expected the old clone back in place and nothing else changed"
  assert_nothing_stashed
  assert_patched_clone
}

test_refresh_restores_the_old_clone_when_the_final_status_fails() {
  installed_home
  local before
  before=$(snapshot)
  STUB_FAIL_STATUS_AT=2 run_install refresh # 1: pre-flight, 2: the status at the end
  assert_nonzero
  assert_out "status"
  assert_out "rolling back"
  [ "$(snapshot)" = "$before" ] || fail "expected the old clone back in place and nothing else changed"
  assert_nothing_stashed
}

test_refresh_recreates_a_broken_clone() {
  # A clone whose main.js is gone (a half-written save, a manual cleanup) is re-created wholesale;
  # the broken folder itself is the stash.
  installed_home
  rm "$(clone_dir)/main.js"
  run_install refresh
  assert_status 0
  assert_patched_clone
  stash_path my-spaces > /dev/null
}
