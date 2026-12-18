# Tests of `install.sh uninstall`: it returns what install changed, nothing else. Beside files-drag
# the clone and the layout stay (only this plugin's traces go, the engine folder among them);
# standalone the Files block returns to the stock mod, the clone is set aside and gone, the layout
# clone stays, and the engine folder is deleted whenever it exists.

# assert_no_aside: no clone is left set aside inside mods/ (the hidden place uninstall uses before
# it deletes for real; the run's $$ suffix makes the name vary).
assert_no_aside() {
  local found
  found=$(ls -d "$HERDR_APP_HOME"/mods/.my-files.*.old 2>/dev/null)
  [ -z "$found" ] || fail "expected no clone set aside in mods/, found: $found"
}

installed_home() {
  new_home
  run_install install
  assert_status 0
  stub_log_clear
}

test_uninstall_beside_files_drag_removes_only_this_plugin_traces() {
  new_home
  with_files_drag_patch
  local files_drag_note layout_before
  files_drag_note=$(cat "$(notes_file)") # the files-drag block, before this plugin's install appends its own
  run_install install
  assert_status 0
  stub_log_clear
  layout_before=$(cksum "$(layout_file)")

  run_install uninstall
  assert_status 0
  assert_stdout "uninstalled"

  # The clone and the layout stay; drag's line is untouched; my block and modules are gone.
  assert_exists "$(clone_dir)/main.js"
  assert_exists "$(layout_file)"
  assert_drag_intact
  assert_line_count "$(clone_dir)/main.js" "$BLOCK_START" 0
  assert_line_count "$(clone_dir)/main.js" "$MOD_INSERT_IMPORT" 0 # the hook's import line goes too
  assert_missing "$(clone_dir)/plantuml-preview.js"
  assert_missing "$(clone_dir)/plantuml-preview-logic.js"
  assert_line_count "$(layout_file)" '"mod": "my-files"' 1
  [ "$(cksum "$(layout_file)")" = "$layout_before" ] || fail "expected the layout to be untouched beside files-drag"
  # The notes keep the files-drag block byte for byte; mine is gone.
  [ "$(cat "$(notes_file)")" = "$files_drag_note" ] || fail "expected the files-drag note to be kept as it was"
  assert_no_note
  # Nothing was cloned, switched, stashed or set aside.
  assert_stub_calls 'do mod.clone' 0
  assert_stub_calls 'do layout.clone' 0
  assert_stub_calls 'do layout.switch' 0
  assert_nothing_stashed
  assert_no_aside
  assert_no_leftover_temp_files
  assert_stdout '"errors": []'
}

test_uninstall_beside_files_drag_deletes_the_engine_folder() {
  new_home
  with_files_drag_patch
  run_install install
  assert_status 0
  mkdir -p "$(engine_dir)/engine" # the folder a later version downloads into
  run_install uninstall
  assert_status 0
  assert_stdout "the engine folder is deleted" # the engine is this plugin's trace too
  assert_missing "$(engine_dir)"
  assert_no_engine_aside # the aside is the deletion's rollback copy, cleaned with the run
}

# assert_no_engine_aside: no engine folder is left set aside in the Herdr home (the hidden place
# uninstall uses before it deletes for real; the run's $$ suffix makes the name vary).
assert_no_engine_aside() {
  local found
  found=$(ls -d "$HERDR_APP_HOME"/.plantuml-preview.*.old 2>/dev/null)
  [ -z "$found" ] || fail "expected no engine set aside in the Herdr home, found: $found"
}

test_uninstall_with_only_the_note_and_the_engine_deletes_the_engine() {
  # The clone is gone by hand (a wiped clone); the note and the engine folder remain: both are
  # this plugin's traces and go, and the run says so.
  installed_home
  rm -rf "$(clone_dir)"
  mkdir -p "$(engine_dir)/engine"
  run_install uninstall
  assert_status 0
  assert_stdout "uninstalled"
  assert_stdout "the engine folder is deleted"
  assert_missing "$(engine_dir)"
  assert_no_note
  assert_no_aside
  assert_no_engine_aside
  assert_nothing_stashed
  assert_no_leftover_temp_files
  assert_stdout '"errors": []'
}

test_uninstall_with_only_the_engine_folder_deletes_it() {
  # A bare engine folder (the download survived everything else) is still this plugin's trace:
  # uninstall removes it and says so, instead of reporting nothing to do.
  new_home
  mkdir -p "$(engine_dir)/engine"
  run_install uninstall
  assert_status 0
  assert_stdout "uninstalled: the engine folder is deleted"
  assert_missing "$(engine_dir)"
  assert_no_engine_aside
  assert_nothing_stashed
  assert_no_leftover_temp_files
  assert_stdout '"errors": []'
}

test_uninstall_standalone_returns_the_files_block_and_removes_the_clone() {
  installed_home
  mkdir -p "$(engine_dir)/engine" # the engine folder a later version would have downloaded
  run_install uninstall
  assert_status 0
  assert_stdout "uninstalled"

  # The Files block of the layout clone points at the stock mod again; the layout clone itself stays.
  assert_exists "$(layout_file)"
  assert_line_count "$(layout_file)" '"mod": "files"' 1
  assert_line_count "$(layout_file)" '"mod": "my-files"' 0
  assert_line_count "$(layout_file)" '"id": "files"' 1
  # The clone is set aside the way the other installers do it — and deleted for real.
  assert_missing "$(clone_dir)"
  assert_no_aside
  # The engine folder is gone, the note is gone, nothing is left behind.
  assert_missing "$(engine_dir)"
  assert_no_note
  assert_nothing_stashed
  assert_no_leftover_temp_files
  assert_shown my-layout # the layout clone stays the shown layout
  assert_stdout '"errors": []'
}

test_uninstall_rolls_back_when_herdrs_status_fails_at_the_end() {
  # uninstall verifies with Herdr's status; a failing status means the work is not verified and is
  # rolled back: the clone, the layout, the note and the engine folder are exactly as they were.
  installed_home
  mkdir -p "$(engine_dir)"
  local before
  before=$(snapshot)
  STUB_FAIL_STATUS_ON_CALL=2 run_install uninstall # the first status is the pre-flight, the second the verification
  assert_nonzero
  assert_out "rolling back"
  [ "$(snapshot)" = "$before" ] || fail "expected the home to be exactly as before the run"
  assert_exists "$(clone_dir)/main.js"
  assert_exists "$(engine_dir)"
  assert_no_aside
  assert_no_leftover_temp_files
}

test_uninstall_with_nothing_installed_reports_nothing_to_do() {
  new_home
  local before
  before=$(snapshot)
  run_install uninstall
  assert_status 0
  assert_out "nothing to uninstall"
  [ "$(snapshot)" = "$before" ] || fail "expected no file to change"
  assert_stdout '"errors": []'
}

test_uninstall_leaves_a_clone_that_carries_nothing_of_this_plugin() {
  # A clone without the block, the modules or another plugin's patch is not this plugin's business.
  new_home
  hand_clone_mod
  hand_clone_layout
  sed 's/"mod": "files"/"mod": "my-files"/' "$(layout_file)" > "$TEST_ROOT/layout.json" \
    && mv "$TEST_ROOT/layout.json" "$(layout_file)"
  local before
  before=$(snapshot)
  run_install uninstall
  assert_status 0
  assert_out "nothing to uninstall"
  [ "$(snapshot)" = "$before" ] || fail "expected no file to change"
  assert_exists "$(clone_dir)/main.js"
}

test_uninstall_refuses_a_damaged_block() {
  installed_home
  printf '%s\n' "$BLOCK_START" >> "$(clone_dir)/main.js" # a start without an end (a hand edit)
  local before
  before=$(snapshot)
  run_install uninstall
  assert_nonzero
  assert_out "damaged"
  assert_out "by hand"
  [ "$(snapshot)" = "$before" ] || fail "expected no file to change"
}

test_uninstall_removes_a_leftover_hooks_import_line() {
  # A hand edit can leave the glue's import line after the regions are already gone: the import is
  # this plugin's trace and goes with the uninstall (the clone and the layout stay beside drag, or
  # standalone as usual — here the whole clone goes).
  installed_home
  local line
  line=$(grep -nF -- "$MOD_INSERT_IMPORT" "$(clone_dir)/main.js" | cut -d: -f1)
  sed "${line}d" "$(clone_dir)/main.js" > "$TEST_ROOT/clone.js" && mv "$TEST_ROOT/clone.js" "$(clone_dir)/main.js" # the import without the regions
  stub_log_clear

  run_install uninstall
  assert_status 0
  assert_stdout "uninstalled"
  assert_missing "$(clone_dir)"
  assert_missing "$(clone_dir)/plantuml-preview.js"
  assert_no_note
  assert_no_aside
}
