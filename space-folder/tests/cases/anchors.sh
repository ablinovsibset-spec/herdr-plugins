# Tests of anchor validation: the script must refuse, naming the file and the reason, before creating anything.
# The stock files in the test home are edited to simulate a Herdr update that moved an anchor.

assert_nothing_created() {
  assert_missing "$(clone_dir)"
  assert_missing "$(layout_file)"
  assert_missing "$(notes_file)"
  assert_keys_unchanged
  assert_nothing_stashed
  assert_shown main
  assert_no_leftover_temp_files
}

test_install_refuses_when_the_import_anchor_is_missing() {
  new_home
  corrupt_stock import remove
  local before
  before=$(snapshot)
  run_install install
  assert_nonzero
  assert_out "$HERDR_APP_HOME/mods/spaces/main.js"
  assert_out "anchor not found"
  [ "$(snapshot)" = "$before" ] || fail "expected no file to change"
  assert_nothing_created
}

test_install_refuses_when_the_import_anchor_is_not_unique() {
  new_home
  corrupt_stock import twice
  local before
  before=$(snapshot)
  run_install install
  assert_nonzero
  assert_out "$HERDR_APP_HOME/mods/spaces/main.js"
  assert_out "anchor found 2 times"
  [ "$(snapshot)" = "$before" ] || fail "expected no file to change"
  assert_nothing_created
}

test_install_refuses_when_the_plus_anchor_is_missing() {
  new_home
  corrupt_stock plus remove
  local before
  before=$(snapshot)
  run_install install
  assert_nonzero
  assert_out "$HERDR_APP_HOME/mods/spaces/main.js"
  assert_out "anchor not found"
  [ "$(snapshot)" = "$before" ] || fail "expected no file to change"
  assert_nothing_created
}

test_install_refuses_when_the_plus_anchor_is_not_unique() {
  new_home
  corrupt_stock plus twice
  local before
  before=$(snapshot)
  run_install install
  assert_nonzero
  assert_out "$HERDR_APP_HOME/mods/spaces/main.js"
  assert_out "anchor found 2 times"
  [ "$(snapshot)" = "$before" ] || fail "expected no file to change"
  assert_nothing_created
}

test_install_refuses_when_the_layout_anchor_is_missing() {
  new_home
  corrupt_stock layout remove
  local before
  before=$(snapshot)
  run_install install
  assert_nonzero
  assert_out "$HERDR_APP_HOME/layouts/main.json"
  assert_out "anchor not found"
  [ "$(snapshot)" = "$before" ] || fail "expected no file to change"
  assert_nothing_created
}

test_install_refuses_when_the_layout_anchor_is_not_unique() {
  new_home
  corrupt_stock layout twice
  local before
  before=$(snapshot)
  run_install install
  assert_nonzero
  assert_out "$HERDR_APP_HOME/layouts/main.json"
  assert_out "anchor found 2 times"
  [ "$(snapshot)" = "$before" ] || fail "expected no file to change"
  assert_nothing_created
}

test_install_refuses_when_the_layout_has_no_spaces_sidebar() {
  # A layout whose sidebar is not the standalone spaces renderer (the 0.1.20 sheet-style main, or
  # terminals/win98): the block this plugin patches is not there, so nothing is created. The
  # sheet-side sidebar is a later version of this plugin.
  new_home
  sed 's/"mod": "spaces"/"mod": "sheet-side"/' "$HERDR_APP_HOME/layouts/main.json" > "$TEST_ROOT/layout.json" \
    && mv "$TEST_ROOT/layout.json" "$HERDR_APP_HOME/layouts/main.json"
  local before
  before=$(snapshot)
  run_install install
  assert_nonzero
  assert_out "$HERDR_APP_HOME/layouts/main.json"
  assert_out "anchor not found"
  [ "$(snapshot)" = "$before" ] || fail "expected no file to change"
  assert_nothing_created
}

test_install_refuses_when_the_stock_mod_already_has_the_edit() {
  # A Herdr update that ships the folder picker itself: the stock has the edit and no longer the
  # stock click handler. The script stops with its anchor message before creating anything.
  new_home
  cp "$PLUGIN_DIR/reference/spaces.main.js" "$HERDR_APP_HOME/mods/spaces/main.js"
  local before
  before=$(snapshot)
  run_install install
  assert_nonzero
  assert_out "$HERDR_APP_HOME/mods/spaces/main.js"
  assert_out "anchor not found"
  assert_no_out "layout.clone"
  [ "$(snapshot)" = "$before" ] || fail "expected no file to change"
  assert_nothing_created
}
