# Tests of refresh (the same copy, check and order scan), of the installer's never-write promise
# (no mode touches a layout), of the script finding its own folder wherever it is run from, and of
# a failed scratch-dir creation being reported, never a silent exit, in every mode.

test_refresh_repeats_the_copy_the_check_and_the_scan() {
  new_home
  seed_mod editor-links with
  write_layout my-layout '["editor-links", "link-to-editor"]' main
  run_install install
  assert_status 0
  # What a plugin update replaces and what a person may have broken by hand: drift in the installed
  # copy. Refresh puts the plugin's files back.
  printf '// drifted\n' >> "$(mod_dir)/main.js"
  run_install refresh
  assert_status 0
  local f
  for f in $MOD_FILES; do
    assert_same_file "$(mod_dir)/$f" "$PLUGIN_DIR/mods/link-to-editor/$f"
  done
  assert_stdout "check passed: $(mod_dir)"
  assert_stdout 'refreshed mods/link-to-editor'
  # The order scan runs again at the end of a refresh: the hint is printed as on install.
  assert_sentence "$(fixture_sentence "$(grep -F $'editor-links\tlink-to-editor' "$ORDER_FIXTURE" | head -n 1)")"
  assert_sentence "$PASTE_LINE"
  assert_stub_calls 'check ' 2
}

test_install_refresh_and_uninstall_never_write_a_layout() {
  new_home
  seed_mod editor-links with
  write_layout my-layout '["editor-links", "link-to-editor"]' main
  write_layout main '["editor-links"]' ""
  local before
  before=$(snapshot_layouts)
  run_install install
  assert_status 0
  [ "$(snapshot_layouts)" = "$before" ] || fail "expected install to change no layout"
  run_install refresh
  assert_status 0
  [ "$(snapshot_layouts)" = "$before" ] || fail "expected refresh to change no layout"
  run_install uninstall
  assert_status 0
  [ "$(snapshot_layouts)" = "$before" ] || fail "expected uninstall to change no layout"
}

test_install_runs_from_any_directory_without_executable_bit() {
  # The plugin is its folder: the script finds its mods/ wherever the folder is copied, and runs
  # with the plain bash of a person or the TUI, executable bit or not.
  new_home
  local copy="$TEST_ROOT/plugin"
  cp -R "$PLUGIN_DIR" "$copy" && chmod -x "$copy/install.sh"
  [ ! -x "$copy/install.sh" ] || fail "expected the copied script to have no executable bit"
  mkdir -p "$TEST_ROOT/somewhere/else"
  OUT="$TEST_ROOT/stdout"; ERR="$TEST_ROOT/stderr"
  (cd "$TEST_ROOT/somewhere/else" && HERDR_APP_HOME="$HERDR_APP_HOME" bash "$copy/install.sh" install) >"$OUT" 2>"$ERR"
  STATUS=$?
  assert_status 0
  local f
  for f in $MOD_FILES; do
    assert_same_file "$(mod_dir)/$f" "$copy/mods/link-to-editor/$f"
  done
  assert_stdout "check passed: $(mod_dir)"
}

# A mode that cannot even get its scratch space says so and stops: mktemp failing (a full or
# read-only TMPDIR) is an error the person hears — the run ends with install.sh's error line, not a
# silent exit. The scratch dir is asked for before any mode runs, so every mode reports it.
test_every_mode_reports_a_failed_scratch_dir_creation() {
  new_home
  printf '#!/bin/sh\nexit 1\n' > "$TEST_ROOT/bin/mktemp"
  chmod +x "$TEST_ROOT/bin/mktemp"
  run_install install
  assert_nonzero
  assert_out 'install.sh: error'
  assert_out 'temporary directory'
  run_install uninstall
  assert_nonzero
  assert_out 'install.sh: error'
  assert_out 'temporary directory'
}

# snapshot_layouts: checksums of every layout file, in a stable order.
snapshot_layouts() {
  local f
  for f in "$HERDR_APP_HOME"/layouts/*.json; do
    [ -f "$f" ] || continue
    cksum "$f"
  done
}
