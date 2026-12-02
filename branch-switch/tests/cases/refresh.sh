# Tests of `install.sh refresh`: re-create the status-bar clone from the current stock mod, replace the
# branches mod, keep the layout clone.

test_refresh_recreates_the_clone_from_the_current_stock_mod_and_keeps_everything_else() {
  installed_home
  # A Herdr update shipped a new stock workspace-status mod (and bumped the recorded version); the user
  # edited the layout clone by hand; the plugin's branches mod was updated too.
  printf '\n// added by a Herdr update\n' >> "$HERDR_APP_HOME/mods/workspace-status/main.js"
  printf '// my manual layout edit\n' >> "$(layout_file)"
  printf '// an older copy of the plugin\n' >> "$(branches_dir)/main.js"
  local layout_before stock_before keys_before
  layout_before=$(cksum "$(layout_file)")
  stock_before=$(cksum "$HERDR_APP_HOME/mods/workspace-status/main.js")
  keys_before=$(keys_checksum)
  stub_log_clear # only what refresh itself does is of interest below

  STUB_HERDR_VERSION=0.1.19 run_install refresh
  assert_status 0
  # The clone is the current stock mod with the edit: the update's line is in, the edit is complete.
  assert_clone_helpers
  assert_line_count "$(clone_dir)/main.js" 'added by a Herdr update' 1
  assert_whole_line_count "$(clone_dir)/main.js" "$MOD_EDIT_LABEL" 1
  assert_whole_line_count "$(clone_dir)/main.js" "$MOD_ANCHOR_LABEL" 0
  grep -qF '"version": "0.1.19"' "$(clone_dir)/mod.json" || fail "expected the new clone to record the current version"
  assert_stdout "note: the stock my-workspace-status mod is not Herdr 0.1.18's"

  # The previous clone is kept under mods-old/, outside mods/: the working, patched clone of the old stock.
  local stash
  stash=$(stash_path)
  assert_exists "$stash/main.js"
  assert_line_count "$stash/main.js" 'added by a Herdr update' 0
  assert_same_file "$stash/main.js" "$PLUGIN_DIR/reference/my-workspace-status.main.js"
  ! ls -d "$HERDR_APP_HOME"/mods/my-workspace-status.old-* 2>/dev/null || fail "expected the old clone to be moved out of mods/"

  # The branches mod is the plugin's copy again; the layout, the keys and the stock files are untouched.
  assert_branches_mod
  [ "$(cksum "$(layout_file)")" = "$layout_before" ] || fail "expected the layout clone to be byte-identical"
  [ "$(cksum "$HERDR_APP_HOME/mods/workspace-status/main.js")" = "$stock_before" ] || fail "expected the stock mod to be untouched"
  [ "$(keys_checksum)" = "$keys_before" ] || fail "expected keys.json to be untouched"
  assert_note_once

  assert_stdout "check passed: $(clone_dir)"
  assert_stdout "check passed: $(branches_dir)"
  assert_stdout '"errors": []'
  assert_stdout "refreshed"
  assert_shown my-layout
  assert_no_leftover_temp_files
  # Herdr re-cloned the status-bar mod only.
  assert_stub_calls 'do mod.clone {"name":"workspace-status","as":"my-workspace-status"}' 1
  assert_stub_calls 'do layout.clone' 0
  assert_stub_calls 'do layout.switch' 0
}

test_refresh_replaces_the_branches_mod_and_leaves_what_herdr_wrote_in_it() {
  installed_home
  add_generated_files
  printf '// changed by hand\n' >> "$(branches_dir)/logic.js"
  run_install refresh
  assert_status 0
  assert_branches_mod
  # jsconfig.json and gpui-kit.d.ts are Herdr's (and the user's, once written): they survive the replace.
  assert_exists "$(branches_dir)/jsconfig.json"
  assert_exists "$(branches_dir)/gpui-kit.d.ts"
  # The status-bar clone is re-created wholesale from the stock mod (Herdr writes its files again on
  # the first load); the previous folder, generated files included, is the stash.
  assert_missing "$(clone_dir)/jsconfig.json"
  assert_exists "$(stash_path)/jsconfig.json"
  assert_no_leftover_temp_files
}

test_refresh_installs_a_missing_branches_mod() {
  installed_home
  rm -rf "$(branches_dir)"
  run_install refresh
  assert_status 0
  assert_branches_mod
}
