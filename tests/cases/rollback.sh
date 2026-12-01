# Tests of rollback: when Herdr fails midway, the home must be exactly as before the run.
# Herdr must keep working on the last working version.

test_install_rolls_back_when_the_mod_check_fails() {
  new_home
  local before
  before=$(snapshot)
  STUB_FAIL_CHECK=1 run_install install
  assert_nonzero
  assert_out "check"
  assert_out "mods/my-files"
  assert_out "rolling back"
  [ "$(snapshot)" = "$before" ] || fail "expected the home to be exactly as before the run"
  assert_missing "$HERDR_APP_HOME/mods/my-files"
  assert_missing "$HERDR_APP_HOME/layouts/my-layout.json"
  assert_missing "$HERDR_APP_HOME/AGENTS.local.md"
  assert_shown main
}

test_install_rolls_back_when_the_layout_clone_fails_after_the_mod_clone() {
  new_home
  local before
  before=$(snapshot)
  STUB_FAIL_CLONE=layout run_install install
  assert_nonzero
  assert_out "layout.clone"
  [ "$(snapshot)" = "$before" ] || fail "expected the home to be exactly as before the run"
  assert_missing "$HERDR_APP_HOME/mods/my-files"
  assert_shown main
}

test_install_rolls_back_when_switching_the_layout_fails() {
  new_home
  hand_clone_layout
  stub_show main
  local layout_before
  layout_before=$(cksum "$HERDR_APP_HOME/layouts/my-layout.json")
  STUB_FAIL_SWITCH=1 run_install install
  assert_nonzero
  assert_out "layout.switch"
  [ "$(cksum "$HERDR_APP_HOME/layouts/my-layout.json")" = "$layout_before" ] || fail "expected the layout clone to be restored unpatched"
  assert_missing "$HERDR_APP_HOME/mods/my-files" # created this run, removed again
  assert_shown main
}
