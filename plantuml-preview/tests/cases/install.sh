# Tests of the standalone install: clones created only when missing, the layout re-pointed, the marked
# block and the sibling modules written into the clone, the note written, the clone layout shown.

test_install_standalone_creates_and_patches_everything() {
  new_home
  local stock_mod stock_layout
  stock_mod=$(cksum "$HERDR_APP_HOME/mods/files/main.js")
  stock_layout=$(cksum "$HERDR_APP_HOME/layouts/main.json")

  run_install install
  assert_status 0

  # The clones were created by Herdr itself (the stub records the commands), the layout is shown.
  assert_stub_calls 'do mod.clone' 1
  assert_stub_calls 'do layout.clone' 1
  assert_patched_mod
  assert_modules
  assert_patched_layout
  assert_note_once
  assert_shown my-layout

  # The hook is the real one: the clone's main.js calls the glue (the import and the three hook
  # lines are asserted by assert_patched_mod), and the glue module in the clone is the plugin's own
  # render pipeline, not a placeholder.
  grep -qF 'renderNow' "$(clone_dir)/plantuml-preview.js" || fail "expected the clone's glue module to carry the render pipeline"
  grep -qF 'previewToggle' "$(clone_dir)/plantuml-preview.js" || fail "expected the clone's glue module to carry the toggle"
  grep -qF 'RENDER_ROOT' "$(clone_dir)/plantuml-preview.js" || fail "expected the clone's glue module to carry the render-folder root"

  # The stock sources are untouched (Herdr rewrites them on every start).
  [ "$(cksum "$HERDR_APP_HOME/mods/files/main.js")" = "$stock_mod" ] || fail "expected the stock mod to be untouched"
  [ "$(cksum "$HERDR_APP_HOME/layouts/main.json")" = "$stock_layout" ] || fail "expected the stock layout to be untouched"
  assert_nothing_stashed
  assert_no_leftover_temp_files

  # Herdr's own check of the clone and its status were shown.
  assert_stub_calls 'check' 1
  assert_stdout '"errors": []'
}

test_install_on_top_of_files_drag_leaves_drag_untouched() {
  new_home
  with_files_drag_patch
  local drag_main layout_before
  drag_main=$(cksum "$(clone_dir)/main.js")
  layout_before=$(cksum "$(layout_file)")

  run_install install
  assert_status 0

  # Both patches are in the same clone: the three marked regions and drag's line, untouched.
  assert_patched_mod
  assert_drag_intact
  [ "$(cksum "$(clone_dir)/main.js")" != "$drag_main" ] || fail "expected the clone to be patched"
  assert_patched_layout
  [ "$(cksum "$(layout_file)")" = "$layout_before" ] || fail "expected the layout to be left alone (already pointed at my-files)"
  assert_modules
  assert_note_once
  assert_line_count "$(notes_file)" '<!-- files-drag start -->' 1
  assert_shown my-layout
  # Nothing was cloned again: the clones existed.
  assert_stub_calls 'do mod.clone' 0
  assert_stub_calls 'do layout.clone' 0
}

test_second_install_reports_already_installed_and_touches_nothing() {
  new_home
  run_install install
  assert_status 0
  stub_log_clear # count only the second run's calls
  local before
  before=$(snapshot)

  run_install install
  assert_status 0
  assert_stdout "already installed"
  [ "$(snapshot)" = "$before" ] || fail "expected the home to be untouched by the second install"
  # The second run changed nothing, Herdr included: no clones, no switch.
  assert_stub_calls 'do mod.clone' 0
  assert_stub_calls 'do layout.clone' 0
  assert_stub_calls 'do layout.switch' 0
}

test_install_patches_an_existing_unpatched_clone_in_place() {
  new_home
  hand_clone_mod
  hand_clone_layout
  stub_show main # the user went back to the stock layout meanwhile
  stub_log_clear # the test counts only its own run's calls
  local provenance
  provenance=$(grep -F '"cloned_from"' "$(layout_file)")

  run_install install
  assert_status 0
  assert_patched_mod
  assert_modules
  assert_patched_layout
  [ "$(grep -F '"cloned_from"' "$(layout_file)")" = "$provenance" ] || fail "expected the existing layout clone to be patched in place, not re-created"
  assert_shown my-layout
  assert_stub_calls 'do mod.clone' 0
  assert_stub_calls 'do layout.clone' 0
}

test_install_creates_a_missing_layout_clone_and_leaves_the_finished_mod_alone() {
  new_home
  run_install install
  assert_status 0
  rm -f "$(layout_file)"
  stub_show main
  stub_log_clear # count only the second run's calls
  local mod_before
  mod_before=$(cksum "$(clone_dir)/main.js")

  run_install install
  assert_status 0
  assert_patched_layout
  [ "$(cksum "$(clone_dir)/main.js")" = "$mod_before" ] || fail "expected the finished mod clone to be left alone"
  assert_shown my-layout
  assert_stub_calls 'do layout.clone' 1
}

test_install_refuses_a_broken_mod_clone() {
  new_home
  mkdir -p "$(clone_dir)" # no main.js inside
  local before
  before=$(snapshot)
  run_install install
  assert_nonzero
  assert_out "$(clone_dir)/main.js"
  assert_out "not a working clone"
  [ "$(snapshot)" = "$before" ] || fail "expected no file to change"
}
