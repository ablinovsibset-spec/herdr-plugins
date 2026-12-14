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

assert_refused_before_creating() {
  assert_nonzero
  assert_out "$HERDR_APP_HOME/mods/sheet-pane/main.js"
  assert_out "$1"
  assert_no_out "layout.clone"
  [ "$(snapshot)" = "$2" ] || fail "expected no file to change"
  assert_nothing_created
}

test_install_refuses_when_the_import_anchor_is_missing() {
  new_home
  corrupt_stock import remove
  local before
  before=$(snapshot)
  run_install install
  assert_refused_before_creating "anchor not found" "$before"
}

test_install_refuses_when_the_import_anchor_is_not_unique() {
  new_home
  corrupt_stock import twice
  local before
  before=$(snapshot)
  run_install install
  assert_refused_before_creating "anchor found 2 times" "$before"
}

test_install_refuses_when_the_init_anchor_is_missing() {
  new_home
  corrupt_stock init remove
  local before
  before=$(snapshot)
  run_install install
  assert_refused_before_creating "anchor not found" "$before"
}

test_install_refuses_when_the_init_anchor_is_not_unique() {
  new_home
  corrupt_stock init twice
  local before
  before=$(snapshot)
  run_install install
  assert_refused_before_creating "anchor found 2 times" "$before"
}

test_install_refuses_when_the_render_anchor_is_missing() {
  new_home
  corrupt_stock render remove
  local before
  before=$(snapshot)
  run_install install
  assert_refused_before_creating "anchor not found" "$before"
}

test_install_refuses_when_the_render_anchor_is_not_unique() {
  new_home
  corrupt_stock render twice
  local before
  before=$(snapshot)
  run_install install
  assert_refused_before_creating "anchor found 2 times" "$before"
}

test_install_refuses_when_the_folder_and_branch_anchor_is_missing() {
  new_home
  corrupt_stock where remove
  local before
  before=$(snapshot)
  run_install install
  assert_refused_before_creating "anchor not found" "$before"
}

test_install_refuses_when_the_folder_and_branch_anchor_is_not_unique() {
  new_home
  corrupt_stock where twice
  local before
  before=$(snapshot)
  run_install install
  assert_refused_before_creating "anchor found 2 times" "$before"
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
  assert_no_out "layout.clone"
  [ "$(snapshot)" = "$before" ] || fail "expected no file to change"
  assert_nothing_created
}

test_install_refuses_when_the_layout_anchor_is_not_unique() {
  # A layout with two tab blocks would have two pane headers: the edit would not be unique.
  new_home
  corrupt_stock layout twice
  local before
  before=$(snapshot)
  run_install install
  assert_nonzero
  assert_out "$HERDR_APP_HOME/layouts/main.json"
  assert_out "anchor found 2 times"
  assert_no_out "layout.clone"
  [ "$(snapshot)" = "$before" ] || fail "expected no file to change"
  assert_nothing_created
}

test_install_refuses_when_the_stock_mod_already_has_the_edit() {
  # A Herdr update that ships the clickable branch name itself: the stock has the edit and no longer
  # the anchors. The script stops with its anchor message before creating anything.
  new_home
  cp "$PLUGIN_DIR/reference/my-sheet-pane.main.js" "$HERDR_APP_HOME/mods/sheet-pane/main.js"
  local before
  before=$(snapshot)
  run_install install
  assert_nonzero
  assert_out "$HERDR_APP_HOME/mods/sheet-pane/main.js"
  assert_out "anchor not found"
  assert_no_out "layout.clone"
  [ "$(snapshot)" = "$before" ] || fail "expected no file to change"
  assert_nothing_created
}

test_install_refuses_without_the_pane_header_mod() {
  # Herdr desktop older than 0.1.20 has no sheet-pane mod (its layout still has a status row): said
  # as what it is, before creating anything.
  new_home
  rm "$HERDR_APP_HOME/mods/sheet-pane/main.js"
  local before
  before=$(snapshot)
  run_install install
  assert_nonzero
  assert_out "$HERDR_APP_HOME/mods/sheet-pane/main.js"
  assert_out "0.1.20 or newer"
  assert_no_out "layout.clone"
  [ "$(snapshot)" = "$before" ] || fail "expected no file to change"
  assert_nothing_created
}

test_install_refuses_a_layout_clone_from_an_older_herdr_with_the_reclone_instruction() {
  # A my-layout cloned before 0.1.20 has the old pane header mod ("pane") and a status row: there is
  # no sheet-pane line to point at the clone. The script says why and how to re-clone, before
  # creating anything.
  new_home
  hand_clone_layout
  sed 's/"mod": "sheet-pane"/"mod": "pane"/' "$(layout_file)" > "$TEST_ROOT/layout.json" && mv "$TEST_ROOT/layout.json" "$(layout_file)"
  stub_show main
  stub_log_clear
  local before
  before=$(snapshot)
  run_install install
  assert_nonzero
  assert_out "anchor not found in $(layout_file)"
  assert_out "cloned from an older Herdr"
  assert_out "layout.clone '{\"name\":\"main\",\"as\":\"my-layout\"}'"
  assert_out "bash \"$PLUGIN_DIR/install.sh\" install"
  assert_no_placeholder_path "$OUT"
  assert_out "Nothing was written"
  [ "$(snapshot)" = "$before" ] || fail "expected no file to change"
  assert_missing "$(clone_dir)"
  assert_shown main
  assert_no_leftover_temp_files
}
