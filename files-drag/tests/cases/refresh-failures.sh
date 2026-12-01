# Tests of `install.sh refresh` when it cannot or must not run.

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

test_refresh_refuses_when_the_stock_anchor_is_missing_before_moving_anything() {
  new_home
  run_install install
  assert_status 0
  corrupt_stock mod remove # a Herdr update moved the anchor
  local before
  before=$(snapshot)
  run_install refresh
  assert_nonzero
  assert_out "$HERDR_APP_HOME/mods/files/main.js"
  assert_out "anchor not found"
  [ "$(snapshot)" = "$before" ] || fail "expected the working clone to be left in place"
  assert_missing "$HERDR_APP_HOME/mods-old"
  assert_shown my-layout
}

test_refresh_restores_the_old_clone_when_the_reclone_fails() {
  new_home
  run_install install
  assert_status 0
  local before
  before=$(snapshot)
  STUB_FAIL_CLONE=mod run_install refresh
  assert_nonzero
  assert_out "mod.clone"
  assert_out "rolling back"
  [ "$(snapshot)" = "$before" ] || fail "expected the old clone back in place and nothing else changed"
  assert_patched_mod
  assert_shown my-layout
}

test_refresh_restores_the_old_clone_when_the_check_fails() {
  new_home
  run_install install
  assert_status 0
  local before
  before=$(snapshot)
  STUB_FAIL_CHECK=1 run_install refresh
  assert_nonzero
  assert_out "rolling back"
  [ "$(snapshot)" = "$before" ] || fail "expected the old clone back in place and nothing else changed"
  assert_patched_mod
  assert_shown my-layout
}

test_refresh_restores_the_old_clone_when_the_stock_mod_already_has_the_drag_line() {
  # A Herdr update that ships drag_paths itself: the re-clone would get the drag source twice. The
  # existing verification of the computed edit refuses; the working clone stays, nothing is in mods-old/.
  new_home
  run_install install
  assert_status 0
  stock_mod_learns_to_drag
  local before
  before=$(snapshot)
  run_install refresh
  assert_nonzero
  assert_out "drag source is not unique"
  assert_out "nothing was written"
  [ "$(snapshot)" = "$before" ] || fail "expected the old clone back in place and nothing else changed"
  assert_nothing_stashed
  assert_patched_mod
  assert_shown my-layout
}

test_refresh_recreates_a_broken_mod_clone() {
  new_home
  run_install install
  assert_status 0
  rm "$HERDR_APP_HOME/mods/my-files/main.js"
  run_install refresh
  assert_status 0
  assert_patched_mod
  stash_path > /dev/null
}
