# Tests of the script's command line: help, argument handling, exit codes.

test_help_lists_the_modes_and_the_rollback_hint() {
  # --help needs neither Herdr nor a Herdr home.
  run_install --help
  assert_status 0
  assert_stdout "install"
  assert_stdout "refresh"
  assert_stdout "uninstall"
  assert_stdout 'layout.switch'
  assert_stdout "ctrl-alt-shift-escape"
  assert_stdout "HERDR_APP_HOME"

  run_install -h
  assert_status 0
  assert_stdout "uninstall"
}

test_bad_arguments_are_rejected_with_the_usage() {
  run_install frobnicate
  assert_status 2
  assert_out "unexpected argument 'frobnicate'"
  assert_out "install"
  assert_out "refresh"
  assert_out "uninstall"
  assert_no_out "unbound"

  run_install refresh extra
  assert_status 2
  assert_out "unexpected argument 'extra'"
  assert_no_out "unbound"
}
