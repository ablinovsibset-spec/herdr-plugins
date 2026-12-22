# Tests of `install.sh uninstall`: delete mods/link-to-editor and nothing else — the mod's settings
# in the app's shared store stay (the README says so), layouts and other mods are left alone, and
# the order scan is an install/refresh thing, not an uninstall thing.

test_uninstall_removes_only_the_mod_folder() {
  new_home
  run_install install
  assert_status 0
  # Foreign things an uninstall must not touch: another mod, a layout, a layout Herdr ships.
  seed_mod editor-links with
  write_layout my-layout '["editor-links", "link-to-editor"]' main
  write_layout main "" ""
  local other_mod my_layout shipped
  other_mod=$(cksum "$HERDR_APP_HOME/mods/editor-links/mod.json")
  my_layout=$(cksum "$(layout_file my-layout)")
  shipped=$(cksum "$(layout_file main)")

  run_install uninstall
  assert_status 0
  assert_missing "$(mod_dir)"
  assert_stdout 'its settings in the shared store stay'
  [ "$(cksum "$HERDR_APP_HOME/mods/editor-links/mod.json")" = "$other_mod" ] \
    || fail "expected mods/editor-links to be untouched"
  [ "$(cksum "$(layout_file my-layout)")" = "$my_layout" ] || fail "expected my-layout to be untouched"
  [ "$(cksum "$(layout_file main)")" = "$shipped" ] || fail "expected the shipped layout to be untouched"
  assert_no_leftover_temp_files

  # Uninstalling again is still a success: there is nothing left to remove.
  run_install uninstall
  assert_status 0
  assert_stdout 'nothing to remove'
}

test_uninstall_does_not_scan_layouts() {
  new_home
  seed_mod editor-links with
  write_layout my-layout '["editor-links"]' main # a layout the hint would fire on
  run_install uninstall
  assert_status 0
  assert_no_stdout "$HINT_MARKER"
  assert_no_stdout "$PASTE_LINE"
  assert_no_stdout "$SHIPPED_MARKER"
}
