# Tests of homes that are only half installed: a clone exists but is not patched, a helper or a mod
# folder is missing, the layout still points at the stock mod. Only what is missing is done.

test_install_patches_an_existing_unpatched_pane_header_clone_in_place() {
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
  rm "$(clone_dir)/pane-branch.js"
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

test_install_restores_a_missing_branches_mod() {
  new_home
  run_install install
  assert_status 0
  rm -rf "$(branches_dir)"
  local clone_before
  clone_before=$(cksum "$(clone_dir)/main.js")
  run_install install
  assert_status 0
  assert_branches_mod
  [ "$(cksum "$(clone_dir)/main.js")" = "$clone_before" ] || fail "expected the finished pane-header clone to be left alone"
}

test_install_replaces_a_changed_branches_mod_and_keeps_what_herdr_wrote_in_it() {
  new_home
  run_install install
  assert_status 0
  add_generated_files
  printf '// changed by hand\n' >> "$(branches_dir)/main.js"
  run_install install
  assert_status 0
  assert_branches_mod
  assert_exists "$(branches_dir)/jsconfig.json"
  assert_exists "$(branches_dir)/gpui-kit.d.ts"
  assert_no_leftover_temp_files
}

test_install_repairs_a_pane_header_pointing_at_the_stock_mod() {
  new_home
  with_files_drag_layout
  run_install install
  assert_status 0
  sed 's/"mod": "my-sheet-pane"/"mod": "sheet-pane"/' "$(layout_file)" > "$TEST_ROOT/layout.json" && mv "$TEST_ROOT/layout.json" "$(layout_file)"
  stub_show main
  run_install install
  assert_status 0
  assert_patched_layout
  assert_line_count "$(layout_file)" '"mod": "my-files"' 1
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

test_install_refuses_a_pane_header_clone_that_is_neither_stock_nor_patched() {
  # Somebody edited the clone's folder-and-branch line: the script cannot tell what it is any more.
  new_home
  hand_clone_mod
  sed "s|^      .child(div().flex_1().truncate().text_color(t.dim).child(p.branch .*)|      .child(div().flex_1().child(p.branch ?? \"\"))|" "$(clone_dir)/main.js" > "$TEST_ROOT/clone.js" \
    && mv "$TEST_ROOT/clone.js" "$(clone_dir)/main.js"
  assert_whole_line_count "$(clone_dir)/main.js" "$MOD_ANCHOR_WHERE" 0
  local before
  before=$(snapshot)
  run_install install
  assert_nonzero
  assert_out "$(clone_dir)/main.js"
  assert_out "neither the stock mod nor this plugin's edit"
  assert_out "refresh"
  assert_out "nothing was written"
  [ "$(snapshot)" = "$before" ] || fail "expected no file to change"
  assert_missing "$(branches_dir)"
  assert_missing "$(layout_file)"
}

test_install_refuses_a_broken_pane_header_clone() {
  new_home
  mkdir -p "$(clone_dir)" # no main.js inside
  local before
  before=$(snapshot)
  run_install install
  assert_nonzero
  assert_out "$(clone_dir)/main.js"
  assert_out "not a working clone"
  [ "$(snapshot)" = "$before" ] || fail "expected no file to change"
  assert_missing "$(branches_dir)"
  assert_missing "$(layout_file)"
}

test_install_restores_a_missing_hotkey_on_a_rerun() {
  new_home
  run_install install
  assert_status 0
  cp "$FIXTURES/keys.json" "$(keys_file)" # the user removed the binding by hand
  local clone_before layout_before
  clone_before=$(cksum "$(clone_dir)/main.js")
  layout_before=$(cksum "$(layout_file)")
  run_install install
  assert_status 0
  assert_keys_binding
  [ "$(cksum "$(clone_dir)/main.js")" = "$clone_before" ] || fail "expected the pane-header clone to be left alone"
  [ "$(cksum "$(layout_file)")" = "$layout_before" ] || fail "expected the layout clone to be left alone"
  assert_no_out "already installed"
}
