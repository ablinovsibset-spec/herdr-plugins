# Tests of what happens when Herdr is not running: the clone and switch commands need its window.

test_install_refuses_without_a_herdr_window_before_touching_anything() {
  new_home
  rm "$HERDR_APP_HOME/herdr-app.sock" # no window
  local before
  before=$(snapshot)
  run_install install
  assert_nonzero
  assert_out "no Herdr window"
  assert_out "open Herdr and re-run"
  [ "$(snapshot)" = "$before" ] || fail "expected no file to change"
  assert_missing "$(clone_dir)"
  assert_missing "$(branches_dir)"
  assert_missing "$(layout_file)"
  assert_shown main
}

test_refresh_refuses_without_a_herdr_window_before_touching_anything() {
  new_home
  run_install install
  assert_status 0
  rm "$HERDR_APP_HOME/herdr-app.sock" # no window
  local before
  before=$(snapshot)
  run_install refresh
  assert_nonzero
  assert_out "no Herdr window"
  assert_out "open Herdr and re-run"
  [ "$(snapshot)" = "$before" ] || fail "expected no file to change"
  assert_nothing_stashed
}

test_uninstall_refuses_without_a_herdr_window_before_touching_anything() {
  new_home
  run_install install
  assert_status 0
  rm "$HERDR_APP_HOME/herdr-app.sock" # no window
  local before
  before=$(snapshot)
  run_install uninstall
  assert_nonzero
  assert_out "no Herdr window"
  assert_out "open Herdr and re-run"
  [ "$(snapshot)" = "$before" ] || fail "expected no file to change"
}

test_installed_rerun_still_needs_the_window_for_the_status() {
  new_home
  run_install install
  assert_status 0
  rm "$HERDR_APP_HOME/herdr-app.sock" # Herdr was closed after the install
  local before
  before=$(snapshot)
  run_install install
  assert_nonzero
  assert_out "status"
  assert_out "open Herdr and re-run"
  [ "$(snapshot)" = "$before" ] || fail "expected no file to change"
}
