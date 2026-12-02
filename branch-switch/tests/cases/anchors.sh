# Tests of anchor validation: the script must refuse, naming the file and the reason, before creating anything.
# The stock files in the test home are edited to simulate a Herdr update that moved an anchor.

assert_nothing_created() {
  assert_missing "$(clone_dir)"
  assert_missing "$(branches_dir)"
  assert_missing "$(layout_file)"
  assert_missing "$(notes_file)"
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
  assert_out "$HERDR_APP_HOME/mods/workspace-status/main.js"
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
  assert_out "$HERDR_APP_HOME/mods/workspace-status/main.js"
  assert_out "anchor found 2 times"
  [ "$(snapshot)" = "$before" ] || fail "expected no file to change"
  assert_nothing_created
}

test_install_refuses_when_the_render_anchor_is_missing() {
  new_home
  corrupt_stock render remove
  local before
  before=$(snapshot)
  run_install install
  assert_nonzero
  assert_out "$HERDR_APP_HOME/mods/workspace-status/main.js"
  assert_out "anchor not found"
  [ "$(snapshot)" = "$before" ] || fail "expected no file to change"
  assert_nothing_created
}

test_install_refuses_when_the_render_anchor_is_not_unique() {
  new_home
  corrupt_stock render twice
  local before
  before=$(snapshot)
  run_install install
  assert_nonzero
  assert_out "$HERDR_APP_HOME/mods/workspace-status/main.js"
  assert_out "anchor found 2 times"
  [ "$(snapshot)" = "$before" ] || fail "expected no file to change"
  assert_nothing_created
}

test_install_refuses_when_the_branch_label_anchor_is_missing() {
  new_home
  corrupt_stock label remove
  local before
  before=$(snapshot)
  run_install install
  assert_nonzero
  assert_out "$HERDR_APP_HOME/mods/workspace-status/main.js"
  assert_out "anchor not found"
  [ "$(snapshot)" = "$before" ] || fail "expected no file to change"
  assert_nothing_created
}

test_install_refuses_when_the_branch_label_anchor_is_not_unique() {
  new_home
  corrupt_stock label twice
  local before
  before=$(snapshot)
  run_install install
  assert_nonzero
  assert_out "$HERDR_APP_HOME/mods/workspace-status/main.js"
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

test_install_refuses_when_the_stock_mod_already_has_the_edit() {
  # A Herdr update that ships the clickable label itself: the stock has the edit and no longer the
  # branch-label anchor. The script stops with its anchor message before creating anything.
  new_home
  cp "$PLUGIN_DIR/reference/my-workspace-status.main.js" "$HERDR_APP_HOME/mods/workspace-status/main.js"
  local before
  before=$(snapshot)
  run_install install
  assert_nonzero
  assert_out "$HERDR_APP_HOME/mods/workspace-status/main.js"
  assert_out "anchor not found"
  assert_no_out "layout.clone"
  [ "$(snapshot)" = "$before" ] || fail "expected no file to change"
  assert_nothing_created
}
