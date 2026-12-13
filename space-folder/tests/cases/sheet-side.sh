# Tests of the sheet-side sidebar — the renderer the stock main layout of Herdr 0.1.20 uses: the same
# "+" flow as the standalone spaces renderer (issue #8), with its own anchors. The sheet-side clone is
# created and patched by the same machinery, importing the same flow and decision module; the layout's
# spaces-part block is the three-line "mod"/"props"/"part" sequence (the single "mod" line appears
# four times in the stock layout, once per part). A layout already using the renderer is re-pointed in
# place; a stock shown layout is cloned first; neither renderer means no sidebar patch.

test_install_sheet_side_repoints_a_cloned_layout_in_place() {
  new_sheet_home
  hand_clone_sheet_layout
  cp "$(layout_file)" "$TEST_ROOT/layout-before.json"
  run_install install
  assert_status 0

  # The sheet-side clone: Herdr's own clone (provenance recorded; its self-opening overlay name
  # rewritten to the clone's, so main.js is not the stock mod's) with the plugin's edit, byte for byte.
  assert_patched_sheet_clone
  assert_line_count "$(sheet_clone_dir)/mod.json" '"cloned_from"' 1
  grep -qF '"name": "sheet-side"' "$(sheet_clone_dir)/mod.json" || fail "expected the clone to record what it was cloned from"
  # The flow helper and the decision module are the same two files the spaces clone imports: the
  # machine guard and the picker flow are shared, not forked.
  assert_clone_helpers_in "$(sheet_clone_dir)"

  # The layout clone: its spaces-part block points at the clone; exactly one line changed.
  assert_patched_sheet_layout
  local changed
  changed=$(diff "$TEST_ROOT/layout-before.json" "$(layout_file)" | grep -c '^[<>]') || true
  [ "$changed" -eq 2 ] || fail "expected exactly one changed line in the layout (one < and one >), got $changed"

  # The stock files are byte-identical; the cmd-n binding is the one keys.json change of the
  # combined install (issue #9), on the stock chord line.
  assert_stock_untouched_sheet
  assert_keys_cmd_n_ours

  # The layout was edited in place (no re-clone, no switch: the clone it patched is the one shown).
  assert_stub_calls 'do mod.clone {"name":"sheet-side","as":"my-sheet-side"}' 1
  assert_stub_calls 'do layout.clone' 0
  assert_stub_calls 'do layout.switch' 0
  assert_shown my-layout
  assert_stdout "check passed: $(sheet_clone_dir)"
  assert_note_once
  assert_nothing_stashed
  assert_no_leftover_temp_files
}

test_install_sheet_side_clones_a_stock_shown_layout_and_switches_to_the_clone() {
  # The fresh 0.1.20 setup: the app shows the stock main layout, whose sidebar is sheet-side. The
  # installer clones the shown layout as my-layout (the layout-clone pattern), re-points the clone's
  # spaces part at the patched sheet-side clone, and the app ends on the clone.
  new_sheet_home
  run_install install
  assert_status 0

  assert_patched_sheet_clone
  assert_clone_helpers_in "$(sheet_clone_dir)"
  assert_patched_sheet_layout
  assert_line_count "$(layout_file)" '"cloned_from"' 1
  assert_stock_untouched_sheet
  assert_keys_cmd_n_ours

  # Herdr did the cloning: the renderer mod first, then the layout (the layout edit anchors on the
  # created clone, so it must exist before anything else).
  assert_stub_calls 'do mod.clone {"name":"sheet-side","as":"my-sheet-side"}' 1
  assert_stub_calls 'do layout.clone {"name":"main","as":"my-layout"}' 1
  local mod_line layout_line
  mod_line=$(stub_log | grep -nF 'do mod.clone' | cut -d: -f1)
  layout_line=$(stub_log | grep -nF 'do layout.clone' | cut -d: -f1)
  [ "$mod_line" -lt "$layout_line" ] || fail "expected the mod clone before the layout clone"

  # layout.clone switched the app to the clone; the note records what was cloned from what.
  assert_shown my-layout
  assert_stdout '"layout": "my-layout"'
  assert_stdout "check passed: $(sheet_clone_dir)"
  assert_note_once
  grep -qF '<!-- space-folder layout: created my-layout from main -->' "$(notes_file)" \
    || fail "expected the note to record that this plugin created my-layout from main"
  assert_nothing_stashed
  assert_no_leftover_temp_files
}

test_install_reports_when_the_shown_layout_references_neither_renderer() {
  # The stock terminals layout: no spaces sidebar at all (issue #8: no sidebar patch, a clear
  # report, and the install still succeeds). The cmd-n flow of issue #9 still installs: the
  # overlay and its binding are the plugin's other entry point, layout-independent by design.
  new_sheet_home
  cp "$FIXTURES/layout-terminals.json" "$HERDR_APP_HOME/layouts/terminals.json"
  stub_show terminals
  run_install install
  assert_status 0
  assert_out "not patched"
  assert_out "terminals"
  assert_out "$HERDR_APP_HOME/layouts/terminals.json"
  assert_out "installed regardless"
  # No sidebar piece was touched: no renderer clone, no layout clone, no switch.
  assert_missing "$(sheet_clone_dir)"
  assert_missing "$(layout_file)"
  assert_stub_calls 'do mod.clone' 0
  assert_stub_calls 'do layout.clone' 0
  assert_stub_calls 'do layout.switch' 0
  assert_shown terminals
  # The hotkey flow is installed: the overlay mod, the cmd-n binding, the note.
  assert_overlay_mod
  assert_keys_cmd_n_ours
  assert_note_once
  assert_stdout "check passed: $(overlay_dir)"
  assert_stdout '"layout": "terminals"'
  assert_no_leftover_temp_files
}

test_install_reports_when_my_layout_references_neither_renderer() {
  # my-layout exists but has no spaces sidebar (a clone of terminals, say): the plugin converges on
  # my-layout like the other plugins, so this is the "neither" case too — reported, not refused, and
  # the cmd-n flow installs anyway.
  new_sheet_home
  cp "$FIXTURES/layout-terminals.json" "$HERDR_APP_HOME/layouts/main.json"
  herdr-app 'do' layout.clone '{"name":"main","as":"my-layout"}' > /dev/null
  assert_line_count "$(layout_file)" '"mod": "terminals-bar"' 1
  run_install install
  assert_status 0
  assert_out "not patched"
  assert_out "my-layout"
  assert_missing "$(sheet_clone_dir)"
  assert_overlay_mod
  assert_keys_cmd_n_ours
  assert_note_once
  assert_shown my-layout
  assert_stub_calls 'do layout.switch' 0
}

# --- uninstall ----------------------------------------------------------------------------------
# Uninstall returns what install changed: the sidebar reference goes back to the stock renderer (only
# while it still points at this plugin's clone), the clone folders and the note go, and no layout is
# ever deleted. The app's shown layout goes back to the layout this plugin cloned my-layout from —
# only when the note's marker says this plugin created it, the app still shows it, and the reference
# was still this plugin's (a shared or hand-rewired my-layout is switched away from never).

test_uninstall_sheet_side_stock_main_case_restores_the_reference_and_the_shown_layout() {
  # The stock-main case of the acceptance list: install cloned main as my-layout and switched the
  # app to it. Uninstall reverts the reference, keeps my-layout (never a layout the plugin deletes),
  # and gives the app the stock layout back.
  new_sheet_home
  run_install install
  assert_status 0
  stub_log_clear
  run_install uninstall
  assert_status 0
  assert_stdout "uninstalled"

  # The spaces part points at the stock renderer again; the other three parts were never touched.
  assert_line_count "$(layout_file)" '"mod": "my-sheet-side"' 0
  assert_line_count "$(layout_file)" '"mod": "sheet-side"' 4
  assert_line_count "$(layout_file)" "$SHEET_LAYOUT_PART" 1
  # The clone and the note are gone; the layout clone the plugin created stays.
  assert_missing "$(sheet_clone_dir)"
  assert_no_note
  assert_exists "$(layout_file)"
  # The app shows the stock layout again: the switch this plugin's install made is reverted.
  assert_shown main
  assert_stub_calls 'do layout.switch {"name":"main"}' 1
  assert_stdout "layout main is shown again"
  # Nothing else was touched.
  assert_stock_untouched_sheet
  assert_keys_unchanged
  assert_nothing_stashed
  assert_no_leftover_temp_files
  assert_stdout '"errors": []'
}

test_uninstall_sheet_side_in_place_case_keeps_the_shown_layout() {
  # The cloned-layout case of the acceptance list: my-layout existed before the install, so the
  # plugin never switched the app to it and never switches away from it on uninstall.
  new_sheet_home
  hand_clone_sheet_layout
  run_install install
  assert_status 0
  stub_log_clear
  run_install uninstall
  assert_status 0
  assert_line_count "$(layout_file)" '"mod": "my-sheet-side"' 0
  assert_line_count "$(layout_file)" '"mod": "sheet-side"' 4
  assert_missing "$(sheet_clone_dir)"
  assert_no_note
  assert_shown my-layout
  assert_stub_calls 'do layout.switch' 0
  assert_nothing_stashed
}

test_uninstall_sheet_side_leaves_a_hand_rewritten_reference_alone() {
  # The reference was rewired by hand to another mod: not this plugin's to revert, and the user has
  # taken the layout over — no switch either. The clone and the note still go.
  new_sheet_home
  hand_clone_sheet_layout
  run_install install
  assert_status 0
  sed 's/"mod": "my-sheet-side"/"mod": "my-sheet-side2"/' "$(layout_file)" > "$TEST_ROOT/layout.json" \
    && mv "$TEST_ROOT/layout.json" "$(layout_file)"
  local before
  before=$(cksum "$(layout_file)")
  run_install uninstall
  assert_status 0
  [ "$(cksum "$(layout_file)")" = "$before" ] || fail "expected the layout to be untouched"
  assert_line_count "$(layout_file)" '"mod": "my-sheet-side2"' 1
  assert_missing "$(sheet_clone_dir)"
  assert_shown my-layout
  assert_stub_calls 'do layout.switch' 0
}

test_uninstall_sheet_side_removes_an_orphaned_renderer_clone_too() {
  # After a layout migration the older renderer's clone may still sit in mods/, referenced by
  # nothing: it is this plugin's folder, so uninstall removes it along with the current one.
  new_sheet_home
  run_install install
  assert_status 0
  mkdir -p "$HERDR_APP_HOME/mods/my-spaces"
  cp "$PLUGIN_DIR/reference/spaces.main.js" "$HERDR_APP_HOME/mods/my-spaces/main.js"
  printf '{ "place": "none", "cloned_from": { "name": "spaces", "version": "0.1.20" } }\n' > "$HERDR_APP_HOME/mods/my-spaces/mod.json"
  run_install uninstall
  assert_status 0
  assert_line_count "$(layout_file)" '"mod": "sheet-side"' 4
  assert_missing "$(sheet_clone_dir)"
  assert_missing "$(clone_dir)"
  assert_no_note
  assert_shown main
}

test_uninstall_sheet_side_reports_when_nothing_is_installed() {
  # The neither-renderer install left only the hotkey flow behind (issue #9), so the uninstall
  # returns exactly that: the binding and the overlay and the note — no sidebar pieces to revert.
  new_sheet_home
  cp "$FIXTURES/layout-terminals.json" "$HERDR_APP_HOME/layouts/terminals.json"
  stub_show terminals
  run_install install
  assert_status 0
  run_install uninstall
  assert_status 0
  assert_stdout "uninstalled"
  assert_missing "$(sheet_clone_dir)"
  assert_missing "$(overlay_dir)"
  assert_missing "$(layout_file)"
  assert_no_note
  assert_keys_unchanged
  assert_shown terminals
  assert_stub_calls 'do layout.switch' 0
}

test_install_sheet_side_rerun_changes_nothing_and_keeps_the_shown_layout() {
  new_sheet_home
  run_install install
  assert_status 0
  stub_show main # the user rolled back to the stock layout by hand: a re-run must not undo that
  local before
  before=$(snapshot)
  run_install install
  assert_status 0
  assert_stdout "already installed"
  [ "$(snapshot)" = "$before" ] || fail "expected a re-run to change no file"
  assert_shown main
  assert_note_once
  assert_stub_calls 'do layout.switch' 0
}

test_note_sheet_side_tells_an_agent_how_to_maintain_the_setup() {
  new_sheet_home
  run_install install
  assert_status 0
  local notes
  notes=$(notes_file)
  grep -qF 'mods/my-sheet-side' "$notes" || fail "expected the note to name the sheet-side clone"
  grep -qF 'sheet-side' "$notes" || fail "expected the note to say what the clone was cloned from"
  grep -qF 'mods/my-spaces' "$notes" || fail "expected the note to name the other renderer's clone (the note is renderer-neutral)"
  grep -qF 'layouts/my-layout.json' "$notes" || fail "expected the note to name the layout clone"
  grep -qF 'space-folder.js' "$notes" || fail "expected the note to say where the flow lives"
  grep -qF 'logic.js' "$notes" || fail "expected the note to name the decision module"
  grep -qF 'install.sh" uninstall' "$notes" || fail "expected the note to name the uninstall command"
  grep -qF 'created my-layout from main' "$notes" || fail "expected the note to record what my-layout was created from"
}

test_note_has_no_creation_marker_when_my_layout_existed() {
  # my-layout was there before the install (files-drag's, or the user's own clone): the note must not
  # claim this plugin created it — that marker is what uninstall's shown-layout revert keys on.
  new_sheet_home
  hand_clone_sheet_layout
  run_install install
  assert_status 0
  ! grep -qF 'created my-layout from' "$(notes_file)" || fail "expected no creation marker for a layout the plugin did not create"
}
