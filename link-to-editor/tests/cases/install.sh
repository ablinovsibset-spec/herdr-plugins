# Tests of `install.sh install` on a home without the plugin, and of a re-run onto what an earlier
# install left. The acceptance criteria's first two lines: the five files exist and the check ran;
# a second install refreshes in place.

test_install_copies_the_five_files_and_checks_them() {
  new_home
  run_install install
  assert_status 0

  # Exactly the five files, byte for byte as the plugin ships them.
  local f
  for f in $MOD_FILES; do
    assert_same_file "$(mod_dir)/$f" "$PLUGIN_DIR/mods/link-to-editor/$f"
  done
  local found
  found=$(ls -A "$(mod_dir)")
  [ "$(printf '%s\n' "$found" | grep -c .)" -eq 5 ] \
    || fail "expected mods/link-to-editor to hold exactly the five mod files, found: $found"

  # Herdr's own check of the installed folder (the exit code is what counts; the WARN line on
  # stderr is normal). Nothing else is called: no cloning, no switching, no status.
  assert_stdout "check passed: $(mod_dir)"
  assert_stub_calls 'check ' 1
  assert_stub_calls 'do ' 0
  assert_no_leftover_temp_files
}

test_install_rerun_replaces_the_copy_in_place() {
  new_home
  run_install install
  assert_status 0
  # What an older version left, and what Herdr writes into the folder on its first load: both go
  # when the mod is replaced (the installer's copy is exactly the five files).
  printf '{ "place": "none", "stale": true }\n' > "$(mod_dir)/mod.json"
  printf '// an older main.js\n' > "$(mod_dir)/main.js"
  printf '{ "compilerOptions": { "checkJs": true } }\n' > "$(mod_dir)/jsconfig.json"
  local before
  before=$(cksum "$PLUGIN_DIR/mods/link-to-editor/main.js")

  run_install install
  assert_status 0
  local f
  for f in $MOD_FILES; do
    assert_same_file "$(mod_dir)/$f" "$PLUGIN_DIR/mods/link-to-editor/$f"
  done
  assert_missing "$(mod_dir)/jsconfig.json"
  [ "$(cksum "$PLUGIN_DIR/mods/link-to-editor/main.js")" = "$before" ] \
    || fail "expected the plugin's main.js to be installed unchanged"
  assert_stdout "check passed: $(mod_dir)"
  assert_stub_calls 'check ' 2 # once per install
  assert_no_leftover_temp_files
}

test_a_failed_check_puts_the_previous_copy_back() {
  new_home
  run_install install
  assert_status 0
  # The previous copy, marked so its return is observable.
  printf '{ "place": "none", "previous": true }\n' > "$(mod_dir)/mod.json"

  STUB_FAIL_CHECK=1 run_install install
  assert_nonzero
  assert_out 'install.sh: error'
  assert_out 'check'
  # Herdr keeps working on the last working version: the previous copy is back, the failed one gone.
  grep -qF '"previous": true' "$(mod_dir)/mod.json" \
    || fail "expected the previous copy to be back in place after a failed check"
  assert_missing "$(mod_dir)/jsconfig.json"
  assert_no_leftover_temp_files
}
