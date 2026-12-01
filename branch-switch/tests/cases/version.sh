# Tests of the layout clone version check: Herdr records the version a clone was made from; when Herdr
# has been updated since, the script points the user at re-cloning the layout (in install and refresh).

# versioned_home: a fresh install records the stub's default version 0.1.18 in the layout clone.
versioned_home() {
  new_home
  run_install install
  assert_status 0
  grep -qF '"version": "0.1.18"' "$(layout_file)" || fail "expected the layout clone to record version 0.1.18"
}

assert_stale_clone_reported() {
  local mode="$1" layout_before
  layout_before=$(cksum "$(layout_file)")
  STUB_HERDR_VERSION=0.1.19 run_install "$mode"
  assert_status 0
  assert_out "0.1.19"
  assert_out "0.1.18"
  assert_out "my-layout.json"
  assert_out "layout.clone"
  assert_out "bash \"$PLUGIN_DIR/install.sh\" install" # the re-clone instruction names the script by its own location
  assert_no_placeholder_path "$OUT"
  assert_missing "$HERDR_APP_HOME/layouts/my-layout.json.old-"* # advice only: nothing is re-cloned behind the user's back
  [ "$(cksum "$(layout_file)")" = "$layout_before" ] || fail "expected the version check to leave the layout clone alone"
}

assert_current_clone_silent() {
  STUB_HERDR_VERSION=0.1.18 run_install "$1"
  assert_status 0
  assert_no_out "cloned from"
  assert_no_out "skipped"
}

assert_version_unavailable_skipped() {
  STUB_FAIL_VERSION=1 run_install "$1"
  assert_status 0
  assert_out "skipped"
  assert_out "--version"
  assert_no_out "cloned from"
}

test_install_reports_a_stale_layout_clone() { versioned_home; assert_stale_clone_reported install; }
test_install_is_quiet_when_the_layout_clone_is_current() { versioned_home; assert_current_clone_silent install; }
test_install_skips_the_version_check_without_a_version() { versioned_home; assert_version_unavailable_skipped install; }
test_refresh_reports_a_stale_layout_clone() { versioned_home; assert_stale_clone_reported refresh; }
test_refresh_is_quiet_when_the_layout_clone_is_current() { versioned_home; assert_current_clone_silent refresh; }
test_refresh_skips_the_version_check_without_a_version() { versioned_home; assert_version_unavailable_skipped refresh; }

test_version_check_reads_a_single_line_layout_clone() {
  versioned_home
  # Herdr may write the clone as one line of JSON.
  tr -d '\n' < "$(layout_file)" > "$TEST_ROOT/flat.json" && mv "$TEST_ROOT/flat.json" "$(layout_file)"
  STUB_HERDR_VERSION=0.1.19 run_install install
  assert_status 0
  assert_out "cloned from Herdr 0.1.18"
  assert_out "Herdr 0.1.19 is running"
}

test_version_check_ignores_another_version_key_before_cloned_from_on_one_line() {
  versioned_home
  # The same single line may carry another "version" (a schema, a theme) in front of cloned_from.
  tr -d '\n' < "$(layout_file)" \
    | sed 's/"cloned_from"/"schema": {"version": "2"}, "cloned_from"/' > "$TEST_ROOT/flat.json" \
    && mv "$TEST_ROOT/flat.json" "$(layout_file)"
  assert_line_count "$(layout_file)" '"version": "2"' 1
  assert_line_count "$(layout_file)" '"version": "0.1.18"' 1
  STUB_HERDR_VERSION=0.1.19 run_install install
  assert_status 0
  assert_out "cloned from Herdr 0.1.18"
  assert_no_out "Herdr 2"
}

test_version_check_skips_when_the_recorded_version_is_unreadable() {
  versioned_home
  grep -vF 'cloned_from' "$(layout_file)" > "$TEST_ROOT/noversion.json" && mv "$TEST_ROOT/noversion.json" "$(layout_file)"
  STUB_HERDR_VERSION=0.1.19 run_install install
  assert_status 0
  assert_out "skipped"
  assert_no_out "cloned from"
}
