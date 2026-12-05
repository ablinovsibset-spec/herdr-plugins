# Tests of homes that are only half installed: a clone exists but is not patched, or one clone is missing.

# hand_clone_layout: create the layout clone the way Herdr does (unpatched, provenance recorded).
hand_clone_layout() {
  herdr-app 'do' layout.clone '{"name":"main","as":"my-layout"}' > /dev/null
  assert_patched_layout_missing
}
assert_patched_layout_missing() { assert_line_count "$HERDR_APP_HOME/layouts/my-layout.json" '"mod": "files"' 1; }

# hand_clone_mod: create the mod clone the way Herdr does (unpatched).
hand_clone_mod() {
  herdr-app 'do' mod.clone '{"name":"files","as":"my-files"}' > /dev/null
  assert_line_count "$HERDR_APP_HOME/mods/my-files/main.js" '.drag_paths(' 0
}

test_install_patches_an_existing_unpatched_layout_and_shows_it() {
  new_home
  hand_clone_layout
  stub_show main # the user went back to the stock layout meanwhile
  local provenance
  provenance=$(grep -F '"cloned_from"' "$HERDR_APP_HOME/layouts/my-layout.json")

  run_install install
  assert_status 0
  assert_patched_layout
  assert_patched_mod
  [ "$(grep -F '"cloned_from"' "$HERDR_APP_HOME/layouts/my-layout.json")" = "$provenance" ] || fail "expected the existing layout clone to be patched in place, not re-created"
  assert_shown my-layout
}

test_install_patches_an_existing_unpatched_mod_in_place() {
  new_home
  hand_clone_mod
  run_install install
  assert_status 0
  assert_patched_mod
  assert_patched_layout
  assert_shown my-layout
}

test_install_creates_a_missing_mod_clone_and_leaves_the_finished_layout_alone() {
  new_home
  run_install install
  assert_status 0
  rm -rf "$HERDR_APP_HOME/mods/my-files"
  local layout_before
  layout_before=$(cksum "$HERDR_APP_HOME/layouts/my-layout.json")

  run_install install
  assert_status 0
  assert_patched_mod
  [ "$(cksum "$HERDR_APP_HOME/layouts/my-layout.json")" = "$layout_before" ] || fail "expected the finished layout clone to be left alone"
  assert_shown my-layout
}

test_install_shows_the_layout_after_a_mod_only_repair() {
  # US20: the user is on main, then the mod clone is lost. Repairing only the mod must still end with
  # my-layout shown, otherwise the repaired drag source is not what Herdr displays.
  new_home
  run_install install
  assert_status 0
  rm -rf "$HERDR_APP_HOME/mods/my-files"
  stub_show main
  local layout_before
  layout_before=$(cksum "$HERDR_APP_HOME/layouts/my-layout.json")

  run_install install
  assert_status 0
  assert_patched_mod
  [ "$(cksum "$HERDR_APP_HOME/layouts/my-layout.json")" = "$layout_before" ] || fail "expected the finished layout clone to be left alone"
  assert_stdout "layout my-layout is now shown"
  assert_shown my-layout
}

test_install_refuses_a_broken_mod_clone() {
  new_home
  mkdir -p "$HERDR_APP_HOME/mods/my-files" # no main.js inside
  local before
  before=$(snapshot)
  run_install install
  assert_nonzero
  assert_out "$HERDR_APP_HOME/mods/my-files/main.js"
  assert_out "not a working clone"
  [ "$(snapshot)" = "$before" ] || fail "expected no file to change"
}
