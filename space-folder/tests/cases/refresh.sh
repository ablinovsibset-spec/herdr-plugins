# Tests of `install.sh refresh`: re-create the renderer clones (whichever are installed) from the
# current stock mods and re-apply the patch, replace the plugin's overlay mod, keep the layout clone
# (manual edits included) and keys.json. The previous clones are stashed under mods-old/, outside
# mods/ — the mods-old discipline of branch-switch.

# installed_sheet_home: a sheet-side world with the plugin installed by the script itself.
installed_sheet_home() {
  new_sheet_home
  run_install install
  assert_status 0
}

test_refresh_recreates_the_clone_from_the_current_stock_mod_and_keeps_everything_else() {
  installed_home
  # A Herdr update shipped a new stock spaces mod (and bumped the recorded version); the user edited
  # the layout clone by hand; the plugin's own mod was updated too.
  printf '\n// added by a Herdr update\n' >> "$HERDR_APP_HOME/mods/spaces/main.js"
  printf '// my manual layout edit\n' >> "$(layout_file)"
  printf '// an older copy of the plugin\n' >> "$(overlay_dir)/main.js"
  local layout_before stock_before keys_before
  layout_before=$(cksum "$(layout_file)")
  stock_before=$(cksum "$HERDR_APP_HOME/mods/spaces/main.js")
  keys_before=$(keys_checksum)
  stub_log_clear # only what refresh itself does is of interest below

  STUB_HERDR_VERSION=0.1.21 run_install refresh
  assert_status 0
  # The clone is the current stock mod with the edit: the update's line is in, the edit is complete.
  assert_clone_helpers
  assert_line_count "$(clone_dir)/main.js" 'added by a Herdr update' 1
  assert_whole_line_count "$(clone_dir)/main.js" "$MOD_EDIT_PLUS" 1
  assert_whole_line_count "$(clone_dir)/main.js" "$MOD_ANCHOR_PLUS" 0
  grep -qF '"version": "0.1.21"' "$(clone_dir)/mod.json" || fail "expected the new clone to record the current version"
  assert_stdout "note: the stock spaces mod is not Herdr 0.1.20's"

  # The previous clone is kept under mods-old/, outside mods/: the working, patched clone of the old
  # stock, byte for byte.
  local stash
  stash=$(stash_path my-spaces)
  assert_exists "$stash/main.js"
  assert_line_count "$stash/main.js" 'added by a Herdr update' 0
  assert_same_file "$stash/main.js" "$PLUGIN_DIR/reference/spaces.main.js"
  ! ls -d "$HERDR_APP_HOME"/mods/my-spaces.old-* 2>/dev/null || fail "expected the old clone to be moved out of mods/"

  # The overlay mod is the plugin's copy again; the layout clone (the manual edit included), the
  # keys and the stock files are untouched.
  assert_overlay_mod
  [ "$(cksum "$(layout_file)")" = "$layout_before" ] || fail "expected the layout clone to be byte-identical"
  [ "$(cksum "$HERDR_APP_HOME/mods/spaces/main.js")" = "$stock_before" ] || fail "expected the stock mod to be untouched"
  [ "$(keys_checksum)" = "$keys_before" ] || fail "expected keys.json to be untouched"
  assert_note_once

  assert_stdout "check passed: $(clone_dir)"
  assert_stdout "check passed: $(overlay_dir)"
  assert_stdout '"errors": []'
  assert_stdout "refreshed"
  assert_shown my-layout
  assert_no_leftover_temp_files
  # Herdr re-cloned the renderer mod only: no layout work, no switching.
  assert_stub_calls 'do mod.clone {"name":"spaces","as":"my-spaces"}' 1
  assert_stub_calls 'do layout.clone' 0
  assert_stub_calls 'do layout.switch' 0
}

test_refresh_replaces_the_overlay_mod_and_leaves_what_herdr_wrote_in_it() {
  installed_home
  add_generated_files
  printf '{ "compilerOptions": { "checkJs": true } }\n' > "$(overlay_dir)/jsconfig.json"
  printf '// changed by hand\n' >> "$(overlay_dir)/logic.js"
  run_install refresh
  assert_status 0
  assert_overlay_mod
  # jsconfig.json and gpui-kit.d.ts are Herdr's (and the user's, once written): they survive the replace.
  assert_exists "$(overlay_dir)/jsconfig.json"
  # The renderer clone is re-created wholesale from the stock mod (Herdr writes its files again on
  # the first load); the previous folder, generated files included, is the stash.
  assert_missing "$(clone_dir)/jsconfig.json"
  assert_exists "$(stash_path my-spaces)/jsconfig.json"
  assert_no_leftover_temp_files
}

test_refresh_installs_a_missing_overlay_mod() {
  installed_home
  rm -rf "$(overlay_dir)"
  run_install refresh
  assert_status 0
  assert_overlay_mod
  assert_stdout "check passed: $(overlay_dir)"
}

test_refresh_recreates_the_sheet_side_clone_from_the_current_stock_mod() {
  installed_sheet_home
  printf '\n// added by a Herdr update\n' >> "$HERDR_APP_HOME/mods/sheet-side/main.js"
  printf '// my manual layout edit\n' >> "$(layout_file)"
  local layout_before keys_before
  layout_before=$(cksum "$(layout_file)")
  keys_before=$(keys_checksum)
  stub_log_clear

  STUB_HERDR_VERSION=0.1.21 run_install refresh
  assert_status 0
  assert_line_count "$(sheet_clone_dir)/main.js" 'added by a Herdr update' 1
  assert_whole_line_count "$(sheet_clone_dir)/main.js" "$SHEET_MOD_EDIT_PLUS" 1
  assert_whole_line_count "$(sheet_clone_dir)/main.js" "$SHEET_MOD_ANCHOR_PLUS" 0
  assert_clone_helpers_in "$(sheet_clone_dir)"
  grep -qF '"version": "0.1.21"' "$(sheet_clone_dir)/mod.json" || fail "expected the new clone to record the current version"
  assert_stdout "note: the stock sheet-side mod is not Herdr 0.1.20's"

  # The spaces clone is never created: refresh re-creates exactly the renderers whose clone is
  # installed (this home's layout references sheet-side's).
  assert_missing "$(clone_dir)"
  assert_stub_calls 'do mod.clone {"name":"sheet-side","as":"my-sheet-side"}' 1
  assert_stub_calls 'do mod.clone {"name":"spaces","as":"my-spaces"}' 0
  assert_stub_calls 'do layout.clone' 0
  assert_stub_calls 'do layout.switch' 0

  # The previous sheet-side clone (whose main.js is the reference's, rewritten self-references and
  # all) is the stash; the layout and the keys are untouched.
  local stash
  stash=$(stash_path my-sheet-side)
  assert_line_count "$stash/main.js" 'added by a Herdr update' 0
  assert_same_file "$stash/main.js" "$PLUGIN_DIR/reference/sheet-side.main.js"
  assert_overlay_mod
  [ "$(cksum "$(layout_file)")" = "$layout_before" ] || fail "expected the layout clone to be byte-identical"
  [ "$(keys_checksum)" = "$keys_before" ] || fail "expected keys.json to be untouched"
  assert_note_once
  assert_stdout "check passed: $(sheet_clone_dir)"
  assert_stdout "refreshed"
  assert_shown my-layout
  assert_no_leftover_temp_files
}

test_refresh_recreates_both_renderer_clones_when_both_are_installed() {
  # After a layout migration the older renderer's clone may still sit in mods/ (the uninstall tests
  # seed the same state): refresh re-creates exactly the renderers whose clone folder is installed,
  # each with its own stash and its own check.
  new_home
  run_install install
  assert_status 0
  mkdir -p "$HERDR_APP_HOME/mods/sheet-side"
  cp "$FIXTURES/sheet-side-main.js" "$HERDR_APP_HOME/mods/sheet-side/main.js"
  cp "$FIXTURES/sheet-side-mod.json" "$HERDR_APP_HOME/mods/sheet-side/mod.json"
  herdr-app 'do' mod.clone '{"name":"sheet-side","as":"my-sheet-side"}' > /dev/null
  stub_log_clear

  run_install refresh
  assert_status 0
  assert_patched_clone
  assert_patched_sheet_clone
  assert_clone_helpers
  assert_clone_helpers_in "$(sheet_clone_dir)"
  assert_stub_calls 'do mod.clone {"name":"spaces","as":"my-spaces"}' 1
  assert_stub_calls 'do mod.clone {"name":"sheet-side","as":"my-sheet-side"}' 1
  local stash
  stash=$(stash_path my-spaces)
  assert_same_file "$stash/main.js" "$PLUGIN_DIR/reference/spaces.main.js"
  stash_path my-sheet-side > /dev/null
  assert_stdout "check passed: $(clone_dir)"
  assert_stdout "check passed: $(sheet_clone_dir)"
  assert_stdout "check passed: $(overlay_dir)"
  assert_stdout "refreshed"
  assert_no_leftover_temp_files
}

test_refresh_replaces_the_overlay_mod_in_a_home_without_a_sidebar_clone() {
  # The neither-renderer install left only the hotkey flow: refresh still rewrites the wrapper mod,
  # and never creates a renderer clone the layout does not reference (that is install's decision).
  new_sheet_home
  cp "$FIXTURES/layout-terminals.json" "$HERDR_APP_HOME/layouts/terminals.json"
  stub_show terminals
  run_install install
  assert_status 0
  printf '// changed by hand\n' >> "$(overlay_dir)/main.js"
  stub_log_clear

  run_install refresh
  assert_status 0
  assert_overlay_mod
  assert_stdout "check passed: $(overlay_dir)"
  assert_missing "$(sheet_clone_dir)"
  assert_missing "$(clone_dir)"
  assert_stub_calls 'do mod.clone' 0
  assert_stdout "refreshed"
  assert_shown terminals
  assert_nothing_stashed
  assert_no_leftover_temp_files
}
