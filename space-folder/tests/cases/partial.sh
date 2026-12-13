# Tests of homes that are only half installed: a clone exists but is not patched, a helper is
# missing, the layout still points at the stock renderer, the layout clone or the overlay mod is
# gone. Only what is missing is done, in place; a clone that is neither stock nor this plugin's edit
# is refused with the refresh instruction.

test_install_patches_an_existing_unpatched_spaces_clone_in_place() {
  new_home
  hand_clone_mod
  cp "$(clone_dir)/mod.json" "$TEST_ROOT/mod.json.before"
  stub_log_clear
  run_install install
  assert_status 0
  assert_patched_clone
  assert_clone_helpers
  # Edited in place, not re-created: Herdr's provenance record is the same file.
  assert_same_file "$(clone_dir)/mod.json" "$TEST_ROOT/mod.json.before"
  assert_stub_calls 'do mod.clone' 0
}

test_install_patches_an_existing_unpatched_sheet_side_clone_in_place() {
  new_sheet_home
  hand_clone_sheet_layout
  herdr-app 'do' mod.clone '{"name":"sheet-side","as":"my-sheet-side"}' > /dev/null
  cp "$(sheet_clone_dir)/mod.json" "$TEST_ROOT/mod.json.before"
  stub_log_clear
  run_install install
  assert_status 0
  assert_patched_sheet_clone
  assert_clone_helpers_in "$(sheet_clone_dir)"
  assert_patched_sheet_layout
  # Edited in place, not re-created: the patch goes onto the clone's own bytes (its self-references
  # were rewritten by Herdr's mod.clone), and the provenance record is the same file.
  assert_same_file "$(sheet_clone_dir)/mod.json" "$TEST_ROOT/mod.json.before"
  assert_stub_calls 'do mod.clone' 0
}

test_install_patches_an_existing_unpatched_layout_and_shows_it() {
  new_home
  hand_clone_layout
  stub_show main # the user went back to the stock layout meanwhile
  local provenance
  provenance=$(grep -F '"cloned_from"' "$(layout_file)")
  stub_log_clear
  run_install install
  assert_status 0
  assert_patched_layout
  assert_patched_clone
  [ "$(grep -F '"cloned_from"' "$(layout_file)")" = "$provenance" ] || fail "expected the existing layout clone to be patched in place, not re-created"
  assert_stub_calls 'do layout.clone' 0
  assert_shown my-layout
}

test_install_restores_a_missing_helper_of_the_clone() {
  new_home
  run_install install
  assert_status 0
  rm "$(clone_dir)/space-folder.js"
  local layout_before
  layout_before=$(cksum "$(layout_file)")
  run_install install
  assert_status 0
  assert_clone_helpers
  [ "$(cksum "$(layout_file)")" = "$layout_before" ] || fail "expected the finished layout clone to be left alone"
  assert_no_out "already installed"
}

test_install_replaces_a_helper_that_differs_from_the_plugins() {
  new_home
  run_install install
  assert_status 0
  printf '\n// edited\n' >> "$(clone_dir)/logic.js"
  run_install install
  assert_status 0
  assert_clone_helpers
}

test_install_repairs_a_spaces_block_pointing_at_the_stock_renderer() {
  # The user rolled the layout's spaces block back to the stock mod by hand: the reference is
  # re-pointed at the clone, without re-cloning anything.
  new_home
  with_files_drag_layout
  run_install install
  assert_status 0
  sed 's/"mod": "my-spaces"/"mod": "spaces"/' "$(layout_file)" > "$TEST_ROOT/layout.json" && mv "$TEST_ROOT/layout.json" "$(layout_file)"
  stub_show main
  stub_log_clear
  run_install install
  assert_status 0
  assert_patched_layout
  assert_line_count "$(layout_file)" '"mod": "my-files"' 1
  assert_stub_calls 'do mod.clone' 0
  assert_stub_calls 'do layout.clone' 0
  assert_shown my-layout
}

test_install_repairs_a_sheet_side_spaces_part_pointing_at_the_stock_renderer() {
  new_sheet_home
  hand_clone_sheet_layout
  run_install install
  assert_status 0
  sed 's/"mod": "my-sheet-side"/"mod": "sheet-side"/' "$(layout_file)" > "$TEST_ROOT/layout.json" && mv "$TEST_ROOT/layout.json" "$(layout_file)"
  stub_show main
  stub_log_clear
  run_install install
  assert_status 0
  assert_patched_sheet_layout
  assert_line_count "$(layout_file)" '"mod": "sheet-side"' 3 # the other three parts were never touched
  assert_stub_calls 'do mod.clone' 0
  assert_stub_calls 'do layout.clone' 0
  assert_shown my-layout
}

test_install_creates_a_missing_layout_clone() {
  new_home
  run_install install
  assert_status 0
  rm "$(layout_file)"
  stub_show main
  stub_log_clear
  run_install install
  assert_status 0
  assert_patched_layout
  assert_line_count "$(layout_file)" '"cloned_from"' 1
  assert_shown my-layout
  assert_stub_calls 'do layout.clone {"name":"main","as":"my-layout"}' 1
}

test_install_refuses_a_clone_that_is_neither_stock_nor_patched() {
  # Somebody edited the clone's click-handler line: the script cannot tell what it is any more.
  new_home
  hand_clone_mod
  sed 's|size(14))))|size(15))))|' "$(clone_dir)/main.js" > "$TEST_ROOT/clone.js" && mv "$TEST_ROOT/clone.js" "$(clone_dir)/main.js"
  assert_whole_line_count "$(clone_dir)/main.js" "$MOD_ANCHOR_PLUS" 0
  local before
  before=$(snapshot)
  run_install install
  assert_nonzero
  assert_out "$(clone_dir)/main.js"
  assert_out "neither the stock mod nor this plugin's edit"
  assert_out "refresh"
  assert_out "nothing was written"
  [ "$(snapshot)" = "$before" ] || fail "expected no file to change"
  assert_missing "$(overlay_dir)"
  assert_missing "$(layout_file)"
}

test_install_refuses_a_broken_clone() {
  new_home
  mkdir -p "$(clone_dir)" # no main.js inside
  local before
  before=$(snapshot)
  run_install install
  assert_nonzero
  assert_out "$(clone_dir)/main.js"
  assert_out "not a working clone"
  assert_out "refresh"
  [ "$(snapshot)" = "$before" ] || fail "expected no file to change"
  assert_missing "$(overlay_dir)"
  assert_missing "$(layout_file)"
}

test_install_finishes_every_missing_piece_of_a_half_written_install_in_place() {
  # An install interrupted before anything was written (or a hand-made clone of both): the renderer
  # clone and the layout clone exist unpatched, the overlay mod is gone, the binding is the stock
  # one, and Herdr already wrote its generated files into the clone — every missing piece is
  # finished in place, and the run ends on the clone.
  new_home
  hand_clone_mod
  hand_clone_layout
  add_generated_files
  stub_show main
  stub_log_clear
  run_install install
  assert_status 0
  assert_patched_clone
  assert_clone_helpers
  assert_patched_layout
  assert_overlay_mod
  assert_keys_cmd_n_ours
  assert_shown my-layout
  assert_exists "$(clone_dir)/gpui-kit.d.ts" # Herdr's generated files survive the repair
  assert_stdout "installed"
  assert_stub_calls 'do mod.clone' 0
  assert_stub_calls 'do layout.clone' 0

  # The next run reports "already installed" and touches nothing (the acceptance flow of #10).
  stub_show main
  local before
  before=$(snapshot)
  stub_log_clear
  run_install
  assert_status 0
  assert_stdout "already installed"
  [ "$(snapshot)" = "$before" ] || fail "expected a re-run to change no file"
  assert_shown main
  assert_stub_calls 'do layout.switch' 0
}
