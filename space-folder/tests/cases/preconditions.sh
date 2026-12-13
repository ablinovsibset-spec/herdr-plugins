# Tests of the preconditions: the script refuses clearly before touching anything.

test_install_fails_without_herdr_app_on_path() {
  new_home
  local before
  before=$(snapshot)
  PATH="/usr/bin:/bin:/usr/sbin:/sbin" run_install install
  assert_nonzero
  assert_out "herdr-app"
  assert_out "PATH"
  assert_no_out "unbound"
  [ "$(grep -c . "$ERR")" -eq 1 ] || fail "expected exactly one error line on stderr, got: $(cat "$ERR")"
  head -n 1 "$ERR" | grep -q '^install.sh: error: ' || fail "expected a plain error line, got: $(cat "$ERR")"
  [ "$(snapshot)" = "$before" ] || fail "expected the Herdr home to be untouched"
}

test_install_fails_when_home_does_not_exist() {
  local missing="$TEST_ROOT/no-such-home"
  HERDR_APP_HOME="$missing" run_install install
  assert_nonzero
  assert_out "$missing"
  assert_out "does not exist"
  assert_missing "$missing"
}

test_install_fails_when_the_plugin_folder_is_incomplete() {
  new_home
  local copy="$TEST_ROOT/plugin"
  cp -R "$PLUGIN_DIR" "$copy" && rm "$copy/mods/space-folder/logic.js"
  local before
  before=$(snapshot)
  OUT="$TEST_ROOT/stdout"; ERR="$TEST_ROOT/stderr"
  bash "$copy/install.sh" install >"$OUT" 2>"$ERR"
  STATUS=$?
  assert_nonzero
  assert_out "mods/space-folder/logic.js"
  assert_out "incomplete"
  [ "$(snapshot)" = "$before" ] || fail "expected the Herdr home to be untouched"
}
