# Tests of the clone version checks: Herdr records the version a clone was made from; when Herdr
# has been updated since, install points the user at re-creating the renderer clones (refresh) and
# at re-cloning the layout (the layout is never re-cloned behind the user's back), in install and
# refresh alike.

# versioned_home: a fresh install records the stub's default version 0.1.20 in the layout clone and
# the renderer clone.
versioned_home() {
  new_home
  run_install install
  assert_status 0
  grep -qF '"version": "0.1.20"' "$(layout_file)" || fail "expected the layout clone to record version 0.1.20"
  grep -qF '"version": "0.1.20"' "$(clone_dir)/mod.json" || fail "expected the renderer clone to record version 0.1.20"
}

# assert_stale_layout_reported MODE: running a mode on a home whose layout clone records 0.1.20 with
# Herdr 0.1.21 running prints the re-clone instruction — both versions, the layout file, the source
# layout Herdr itself recorded (not a hard-coded name), the script by its own location — and
# re-clones nothing.
assert_stale_layout_reported() {
  local mode="$1" layout_before
  layout_before=$(cksum "$(layout_file)")
  STUB_HERDR_VERSION=0.1.21 run_install "$mode"
  assert_status 0
  assert_out "Herdr 0.1.21 is running"
  assert_out "was cloned from Herdr 0.1.20's main"
  assert_out "$(layout_file)"
  assert_out "layout.clone"
  assert_out "bash \"$PLUGIN_DIR/install.sh\" install" # the re-clone instruction names the script by its own location
  assert_no_placeholder_path "$OUT"
  assert_missing "$HERDR_APP_HOME/layouts/my-layout.json.old-"* # advice only: nothing is re-cloned behind the user's back
  [ "$(cksum "$(layout_file)")" = "$layout_before" ] || fail "expected the version check to leave the layout clone alone"
}

test_install_reports_a_stale_layout_clone() {
  versioned_home
  assert_stale_layout_reported install
}

test_refresh_reports_a_stale_layout_clone() {
  versioned_home
  assert_stale_layout_reported refresh
}

test_install_reports_a_stale_renderer_clone() {
  # The renderer clones are what refresh re-creates, so their staleness says so — naming the clone,
  # both versions and the refresh command, while re-cloning nothing (refresh is the user's call).
  versioned_home
  local clone_before stock_before
  clone_before=$(cksum "$(clone_dir)/main.js")
  stock_before=$(cksum "$HERDR_APP_HOME/mods/spaces/main.js")
  STUB_HERDR_VERSION=0.1.21 run_install install
  assert_status 0
  assert_out "Herdr 0.1.21 is running"
  assert_out "mods/my-spaces was cloned from Herdr 0.1.20's spaces"
  assert_out "bash \"$PLUGIN_DIR/install.sh\" refresh"
  assert_no_placeholder_path "$OUT"
  assert_out "already installed" # the re-run found everything in place; the hint is why refresh exists
  assert_missing "$HERDR_APP_HOME/mods-old" # advice only: refresh was not run behind the user's back
  [ "$(cksum "$(clone_dir)/main.js")" = "$clone_before" ] || fail "expected the version check to leave the clone alone"
  [ "$(cksum "$HERDR_APP_HOME/mods/spaces/main.js")" = "$stock_before" ] || fail "expected the version check to leave the stock mod alone"
}

test_install_reports_a_stale_sheet_side_renderer_clone() {
  new_sheet_home
  run_install install
  assert_status 0
  STUB_HERDR_VERSION=0.1.21 run_install install
  assert_status 0
  assert_out "mods/my-sheet-side was cloned from Herdr 0.1.20's sheet-side"
  assert_out "bash \"$PLUGIN_DIR/install.sh\" refresh"
  assert_missing "$HERDR_APP_HOME/mods-old"
}

test_install_is_quiet_when_the_clones_are_current() {
  versioned_home
  run_install install
  assert_status 0
  assert_no_out "cloned from Herdr"
  assert_no_out "skipped"
}

test_refresh_is_quiet_when_the_layout_clone_is_current() {
  # The renderer clones were just re-created at the running version; the layout clone records it too.
  versioned_home
  run_install refresh
  assert_status 0
  assert_no_out "cloned from Herdr"
  assert_no_out "skipped"
}

test_install_skips_the_version_checks_without_a_version() {
  versioned_home
  STUB_FAIL_VERSION=1 run_install install
  assert_status 0
  assert_out "skipped"
  assert_out "--version"
  assert_no_out "cloned from Herdr"
}

test_refresh_skips_the_version_check_without_a_version() {
  versioned_home
  STUB_FAIL_VERSION=1 run_install refresh
  assert_status 0
  assert_out "skipped"
  assert_no_out "cloned from Herdr"
}

test_version_check_reads_a_single_line_layout_clone() {
  versioned_home
  # Herdr may write the clone as one line of JSON.
  tr -d '\n' < "$(layout_file)" > "$TEST_ROOT/flat.json" && mv "$TEST_ROOT/flat.json" "$(layout_file)"
  STUB_HERDR_VERSION=0.1.21 run_install install
  assert_status 0
  assert_out "cloned from Herdr 0.1.20"
  assert_out "Herdr 0.1.21 is running"
}

test_version_check_ignores_another_version_key_before_cloned_from_on_one_line() {
  versioned_home
  # The same single line may carry another "version" (a schema, a theme) in front of cloned_from.
  tr -d '\n' < "$(layout_file)" \
    | sed 's/"cloned_from"/"schema": {"version": "2"}, "cloned_from"/' > "$TEST_ROOT/flat.json" \
    && mv "$TEST_ROOT/flat.json" "$(layout_file)"
  assert_line_count "$(layout_file)" '"version": "2"' 1
  assert_line_count "$(layout_file)" '"version": "0.1.20"' 1
  STUB_HERDR_VERSION=0.1.21 run_install install
  assert_status 0
  assert_out "cloned from Herdr 0.1.20"
  assert_no_out "Herdr 2"
}

test_version_check_skips_when_the_recorded_layout_version_is_unreadable() {
  versioned_home
  grep -vF 'cloned_from' "$(layout_file)" > "$TEST_ROOT/noversion.json" && mv "$TEST_ROOT/noversion.json" "$(layout_file)"
  run_install install
  assert_status 0
  assert_out "skipped"
  assert_no_out "cloned from Herdr"
}
