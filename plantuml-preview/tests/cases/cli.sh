# Tests of the script's command line: help, argument handling, exit codes.

test_help_works_without_herdr() {
  # --help needs neither Herdr nor a Herdr home.
  run_install --help
  assert_status 0
  assert_stdout "install"
  assert_stdout "uninstall"
  assert_stdout "HERDR_APP_HOME"

  run_install -h
  assert_status 0
  assert_stdout "uninstall"
}

test_bad_arguments_are_rejected_with_the_usage() {
  run_install frobnicate
  assert_status 2
  assert_out "unexpected argument 'frobnicate'"
  assert_out "install or uninstall"

  run_install refresh # the refresh action arrives with its own ticket
  assert_status 2
  assert_out "unexpected argument 'refresh'"
}

test_install_rejects_extra_arguments() {
  new_home
  local before
  before=$(snapshot)
  run_install install extra
  assert_status 2
  assert_out "unexpected argument"
  [ "$(snapshot)" = "$before" ] || fail "expected no file to change"
}

test_install_stays_in_place_when_only_the_note_cannot_be_written() {
  new_home
  mkdir "$HERDR_APP_HOME/AGENTS.local.md" # cannot be appended to
  run_install install
  assert_nonzero
  assert_out "AGENTS.local.md"
  # The install itself worked: a failed note must not undo it.
  assert_patched_mod
  assert_modules
  assert_patched_layout
  assert_shown my-layout
}
