# Tests of a layout referencing BOTH sidebar renderers — the sheet sidebar of 0.1.20 plus a standalone
# spaces list, a hand-built mix of the two sidebar eras. Install must patch every renderer the layout
# references (the spaces block AND the sheet sidebar's spaces part), each with its own clone, the
# layout written once from the chained edits; uninstall already returned both, and still does.

test_install_patches_both_renderers_a_layout_references() {
  new_both_home
  run_install install
  assert_status 0

  # Both renderer clones: Herdr's own (provenance recorded), each patched with the same two edits,
  # each importing the same flow and decision module.
  assert_patched_clone
  assert_patched_sheet_clone
  assert_line_count "$(clone_dir)/mod.json" '"cloned_from"' 1
  assert_line_count "$(sheet_clone_dir)/mod.json" '"cloned_from"' 1
  assert_clone_helpers
  assert_clone_helpers_in "$(sheet_clone_dir)"
  assert_machine_flows_untouched

  # The layout clone: BOTH sidebar references re-pointed at the clones; the other three sheet parts
  # and the block ids stay stock; the app ends on the clone.
  assert_patched_both_layout
  assert_line_count "$(layout_file)" '"cloned_from"' 1
  assert_shown my-layout

  # Herdr did the cloning: both renderer mods first, then the layout.
  assert_stub_calls 'do mod.clone {"name":"spaces","as":"my-spaces"}' 1
  assert_stub_calls 'do mod.clone {"name":"sheet-side","as":"my-sheet-side"}' 1
  assert_stub_calls 'do layout.clone {"name":"main","as":"my-layout"}' 1
  local mod_line layout_line
  mod_line=$(stub_log | grep -nF 'do mod.clone' | head -n 1 | cut -d: -f1)
  layout_line=$(stub_log | grep -nF 'do layout.clone' | cut -d: -f1)
  [ "$mod_line" -lt "$layout_line" ] || fail "expected the mod clones before the layout clone"

  # The stock files of both worlds are byte-identical; the cmd-n binding is the one keys.json change.
  assert_stock_untouched_both
  assert_keys_cmd_n_ours
  assert_stdout "check passed: $(clone_dir)"
  assert_stdout "check passed: $(sheet_clone_dir)"
  assert_stdout "check passed: $(overlay_dir)"
  grep -qF '<!-- space-folder layout: created my-layout from main -->' "$(notes_file)" \
    || fail "expected the note to record that this plugin created my-layout from main"
  assert_note_once
  assert_nothing_stashed
  assert_no_leftover_temp_files
}

test_install_both_renderers_rerun_changes_nothing_and_keeps_the_shown_layout() {
  new_both_home
  run_install install
  assert_status 0
  stub_show main # the user rolled back to the stock layout by hand: a re-run must not undo that
  local before
  before=$(snapshot)
  run_install
  assert_status 0
  assert_stdout "already installed"
  assert_stdout "mods/my-spaces"
  assert_stdout "mods/my-sheet-side"
  [ "$(snapshot)" = "$before" ] || fail "expected a re-run to change no file"
  assert_shown main
  assert_stub_calls 'do layout.switch' 0
}

test_install_repairs_one_reference_of_a_both_layout_leaving_the_other() {
  # The standalone spaces block was rolled back to the stock renderer by hand; the sheet sidebar's
  # part was not. The repair re-points only the missing reference: no re-cloning, one layout write
  # that carries only the needed edit.
  new_both_home
  run_install install
  assert_status 0
  sed 's/"mod": "my-spaces"/"mod": "spaces"/' "$(layout_file)" > "$TEST_ROOT/layout.json" && mv "$TEST_ROOT/layout.json" "$(layout_file)"
  stub_show main
  stub_log_clear
  run_install install
  assert_status 0
  assert_patched_both_layout
  assert_patched_clone
  assert_patched_sheet_clone
  assert_stub_calls 'do mod.clone' 0
  assert_stub_calls 'do layout.clone' 0
  assert_shown my-layout
}

test_uninstall_returns_both_references_and_removes_both_clones() {
  new_both_home
  run_install install
  assert_status 0
  stub_log_clear
  run_install uninstall
  assert_status 0
  assert_stdout "uninstalled"

  # Both sidebar references go back to the stock renderers; the other three sheet parts were never
  # touched; the layout itself is never deleted.
  assert_line_count "$(layout_file)" '"mod": "spaces"' 1
  assert_line_count "$(layout_file)" '"mod": "my-spaces"' 0
  assert_line_count "$(layout_file)" '"mod": "sheet-side"' 4
  assert_line_count "$(layout_file)" '"mod": "my-sheet-side"' 0
  assert_exists "$(layout_file)"
  # Both clones, the overlay and the note are gone; the stock files and the keys are as shipped.
  assert_missing "$(clone_dir)"
  assert_missing "$(sheet_clone_dir)"
  assert_missing "$(overlay_dir)"
  assert_no_note
  assert_stock_untouched_both
  assert_keys_unchanged
  # The app shows the stock layout again: the switch this plugin's install made is reverted.
  assert_shown main
  assert_stub_calls 'do layout.switch {"name":"main"}' 1
  assert_stdout "layout main is shown again"
  assert_nothing_stashed
  assert_no_leftover_temp_files
}

test_install_both_renderers_rolls_back_when_the_layout_clone_fails() {
  # Both renderer clones were created, then the layout clone fails: everything this run made comes
  # back — both clone folders — and the home is exactly as before.
  new_both_home
  local before
  before=$(snapshot)
  STUB_FAIL_CLONE=layout run_install install
  assert_nonzero
  assert_out "layout.clone"
  assert_rolled_back "$before"
  assert_missing "$(clone_dir)"
  assert_missing "$(sheet_clone_dir)"
  assert_missing "$(layout_file)"
  assert_shown main
}

test_install_both_renderers_rolls_back_when_the_check_of_a_clone_fails() {
  # Everything was written (both clones, the chained layout edit, the overlay, the binding); Herdr's
  # check of one clone refuses it all comes back — both clones, the reverted layout, the stock keys.
  new_both_home
  local before
  before=$(snapshot)
  STUB_FAIL_CHECK_MOD=my-sheet-side run_install install
  assert_nonzero
  assert_out "check"
  assert_out "mods/my-sheet-side"
  assert_rolled_back "$before"
  assert_missing "$(clone_dir)"
  assert_missing "$(sheet_clone_dir)"
  assert_missing "$(layout_file)"
  assert_missing "$(notes_file)"
  assert_keys_unchanged
  assert_shown main # layout.clone had shown the clone: the rollback shows main again
  assert_stub_calls 'do layout.switch {"name":"main"}' 1
}
