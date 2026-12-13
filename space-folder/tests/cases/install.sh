# Tests of `install.sh install` on a stock home, and on one that files-drag already shares with it.

test_install_from_scratch_clones_the_spaces_renderer_and_repoints_the_layout() {
  new_home
  run_install install
  assert_status 0

  # The spaces clone: Herdr's own clone (provenance recorded, main.js byte-identical to the stock
  # one before the edit) with the plugin's edit applied, byte for byte.
  assert_patched_clone
  assert_line_count "$(clone_dir)/mod.json" '"cloned_from"' 1
  grep -qF '"name": "spaces"' "$(clone_dir)/mod.json" || fail "expected the clone to record what it was cloned from"
  # The flow helper and the decision module the clone imports as ./name.js, as the plugin ships them.
  assert_clone_helpers
  # The plugin's own overlay mod (what cmd-n will open): the plugin's files, checked by Herdr itself.
  assert_overlay_mod
  assert_stdout "check passed: $(overlay_dir)"
  # The per-machine entry points of the same file keep the stock command, exactly as they were.
  assert_machine_flows_untouched

  # The layout clone: the spaces block points at the clone and keeps its id; provenance recorded;
  # the Files block (files-drag's) is untouched.
  assert_patched_layout
  assert_line_count "$(layout_file)" '"cloned_from"' 1
  assert_line_count "$(layout_file)" '"mod": "files"' 1

  # The stock files are byte-identical; the hotkey map carries exactly this plugin's cmd-n edit.
  assert_stock_untouched
  assert_keys_cmd_n_ours

  # Herdr did the cloning: the spaces mod first, then the layout (the clone's main.js is what gets
  # patched, so it must exist before anything else).
  assert_stub_calls 'do mod.clone {"name":"spaces","as":"my-spaces"}' 1
  assert_stub_calls 'do layout.clone {"name":"main","as":"my-layout"}' 1
  local mod_line layout_line
  mod_line=$(stub_log | grep -nF 'do mod.clone' | cut -d: -f1)
  layout_line=$(stub_log | grep -nF 'do layout.clone' | cut -d: -f1)
  [ "$mod_line" -lt "$layout_line" ] || fail "expected the mod clone before the layout clone"
  assert_nothing_stashed
}

test_install_checks_the_clone_shows_the_status_and_ends_on_the_cloned_layout() {
  new_home
  run_install install
  assert_status 0
  # Herdr's own check of the clone (the exit code is what counts; the WARN line on stderr is normal).
  assert_stdout "check passed: $(clone_dir)"
  assert_stdout '"errors": []'
  assert_stdout '"layout": "my-layout"'
  # layout.clone shows the clone; nothing is left behind in the home.
  assert_shown my-layout
  assert_no_leftover_temp_files
  assert_nothing_stashed
}

test_install_onto_a_files_drag_layout_edits_only_the_spaces_block() {
  new_home
  with_files_drag_layout
  cp "$(layout_file)" "$TEST_ROOT/layout-before.json"
  local my_files_before
  my_files_before=$(cksum "$HERDR_APP_HOME/mods/my-files/main.js")
  run_install install
  assert_status 0
  assert_patched_layout
  assert_line_count "$(layout_file)" '"mod": "my-files"' 1
  assert_line_count "$(layout_file)" '"mod": "files"' 0
  # Exactly one line of the layout changed: the spaces block's mod.
  local changed
  changed=$(diff "$TEST_ROOT/layout-before.json" "$(layout_file)" | grep -c '^[<>]') || true
  [ "$changed" -eq 2 ] || fail "expected exactly one changed line in the layout (one < and one >), got $changed"
  # files-drag's mod clone is untouched, and the layout was edited in place, not re-created.
  [ "$(cksum "$HERDR_APP_HOME/mods/my-files/main.js")" = "$my_files_before" ] || fail "expected mods/my-files to be untouched"
  assert_stub_calls 'do layout.clone' 0
  assert_stub_calls 'do layout.switch {"name":"my-layout"}' 1 # this run did some work: the clone is shown
  assert_shown my-layout
}

test_install_rerun_changes_nothing_and_keeps_the_shown_layout() {
  new_home
  run_install install
  assert_status 0
  stub_show main # the user rolled back to the stock layout by hand: a re-run must not undo that
  local before
  before=$(snapshot)

  run_install
  assert_status 0
  assert_stdout "already installed"
  [ "$(snapshot)" = "$before" ] || fail "expected a re-run to change no file"
  assert_shown main
  assert_note_once

  # Still reports Herdr's own view: the mod check and the status.
  assert_stdout "check passed: $(clone_dir)"
  assert_stdout '"layout": "main"'
  assert_stub_calls 'do layout.switch' 0
}

test_install_ignores_what_herdr_writes_into_the_mod_folders() {
  # Herdr writes jsconfig.json and gpui-kit.d.ts into a mod folder on its first load: a re-run must
  # not mistake their presence for a changed mod.
  new_home
  run_install install
  assert_status 0
  add_generated_files
  local before
  before=$(snapshot)
  run_install install
  assert_status 0
  assert_stdout "already installed"
  [ "$(snapshot)" = "$before" ] || fail "expected a re-run to change no file"
  assert_exists "$(clone_dir)/gpui-kit.d.ts"
}

test_install_shows_the_layout_after_a_repair_even_when_the_user_went_back_to_main() {
  # The user is on main, then the spaces clone is lost. Repairing only the clone must still end
  # with my-layout shown, otherwise the repaired "+" is not what Herdr displays.
  new_home
  run_install install
  assert_status 0
  rm -rf "$(clone_dir)"
  stub_show main
  local layout_before
  layout_before=$(cksum "$(layout_file)")
  run_install install
  assert_status 0
  assert_patched_clone
  assert_clone_helpers
  [ "$(cksum "$(layout_file)")" = "$layout_before" ] || fail "expected the finished layout clone to be left alone"
  assert_stdout "layout my-layout is now shown"
  assert_stdout "installed"
  assert_shown my-layout
  assert_note_once
}

test_install_restores_a_missing_overlay_mod_without_touching_the_shown_layout() {
  # The overlay mod is a plugin-owned artifact like the clone: losing it is repaired in place,
  # without re-cloning anything or touching the layout. A repair of only such artifacts (the
  # overlay, the cmd-n binding) never switches the shown layout: the user may have deliberately
  # gone back to a stock layout, and nothing on screen changed.
  new_home
  run_install install
  assert_status 0
  rm -rf "$(overlay_dir)"
  stub_show main
  local layout_before
  layout_before=$(cksum "$(layout_file)")
  run_install install
  assert_status 0
  assert_overlay_mod
  assert_stdout "check passed: $(overlay_dir)"
  [ "$(cksum "$(layout_file)")" = "$layout_before" ] || fail "expected the layout clone to be left alone"
  assert_shown main # the repair switched nothing
  assert_no_stdout "is now shown"
  assert_stub_calls 'do layout.switch' 0
}

test_install_replaces_a_changed_overlay_mod_keeping_herdrs_generated_files() {
  # A person (or an older plugin version) changed the overlay's main.js, and Herdr wrote its
  # generated files into the folder: the repair replaces the plugin's own files byte for byte and
  # keeps the generated ones.
  new_home
  run_install install
  assert_status 0
  printf '// a hand edit\n' > "$(overlay_dir)/main.js"
  printf '{ "compilerOptions": { "checkJs": true } }\n' > "$(overlay_dir)/jsconfig.json"
  run_install install
  assert_status 0
  assert_overlay_mod
  assert_exists "$(overlay_dir)/jsconfig.json"
  assert_stdout "check passed: $(overlay_dir)"
}

test_install_runs_from_any_directory_without_executable_bit() {
  # The plugin is its folder: the script finds its own mods/ and reference/ wherever it is copied.
  new_home
  local copy="$TEST_ROOT/plugin"
  cp -R "$PLUGIN_DIR" "$copy" && chmod -x "$copy/install.sh"
  [ ! -x "$copy/install.sh" ] || fail "expected the copied script to have no executable bit"
  mkdir -p "$TEST_ROOT/somewhere/else"
  OUT="$TEST_ROOT/stdout"; ERR="$TEST_ROOT/stderr"
  (cd "$TEST_ROOT/somewhere/else" && bash "$copy/install.sh" install) >"$OUT" 2>"$ERR"
  STATUS=$?
  assert_status 0
  assert_installed
  assert_shown my-layout
  # The script finds itself where it is, not where it was run from: the note names the copy.
  local copy_dir
  copy_dir=$(cd "$TEST_ROOT/plugin" && pwd)
  grep -qF "bash \"$copy_dir/install.sh\"" "$HERDR_APP_HOME/AGENTS.local.md" || fail "expected the note to name the copy at \"$copy_dir/install.sh\""
  ! grep -qF "$PLUGIN_DIR/install.sh" "$HERDR_APP_HOME/AGENTS.local.md" || fail "expected the note not to name the original plugin folder"
}

# files_drag_after_space_folder: seed the stock Files mod from files-drag's own fixtures (when that
# plugin sits next to this one, as in the repository) and run its real installer in this home: the two
# plugins share my-layout, each editing its own block, whichever installs first.
test_files_drag_installs_after_space_folder_into_the_same_layout() {
  local files_drag="$PLUGIN_DIR/../files-drag" out err rc
  [ -f "$files_drag/install.sh" ] || { echo "files-drag is not next to this plugin: the cross-install check is skipped" >&2; return 0; }
  new_home
  mkdir -p "$HERDR_APP_HOME/mods/files"
  cp "$files_drag/tests/fixtures/mod-main.js" "$HERDR_APP_HOME/mods/files/main.js"
  cp "$files_drag/tests/fixtures/mod.json" "$HERDR_APP_HOME/mods/files/mod.json"
  run_install install
  assert_status 0
  assert_patched_layout

  # files-drag finds my-layout present and unpatched: it edits its own block and does not re-clone.
  out="$TEST_ROOT/files-drag.out"; err="$TEST_ROOT/files-drag.err"
  bash "$files_drag/install.sh" install >"$out" 2>"$err"
  rc=$?
  [ "$rc" -eq 0 ] || fail "expected files-drag's install to succeed, got exit $rc: $(cat "$err")"
  assert_line_count "$(layout_file)" '"mod": "my-files"' 1
  assert_line_count "$(layout_file)" '"mod": "my-spaces"' 1
  assert_line_count "$(layout_file)" '"mod": "spaces"' 0
  assert_line_count "$(layout_file)" '"mod": "files"' 0
  assert_note_once
  assert_line_count "$(notes_file)" '<!-- files-drag start -->' 1

  # A re-run of either installer finds everything in place and switches nothing.
  stub_show main
  local before
  before=$(snapshot)
  run_install install
  assert_status 0
  assert_stdout "already installed"
  bash "$files_drag/install.sh" install >>"$out" 2>"$err"
  grep -qF 'already installed' "$out" || fail "expected files-drag's re-run to say already installed"
  [ "$(snapshot)" = "$before" ] || fail "expected neither re-run to change a file"
  assert_shown main
}
