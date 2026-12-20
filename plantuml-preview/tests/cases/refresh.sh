# Tests of refresh: the marked block and the sibling modules are re-applied onto the current Files
# clone after the anchors were validated against the clone that is actually there; files-drag's
# block is untouched. A stale standalone clone (no other plugin's block, the anchors gone) is
# re-created from the current stock Files mod the way install does it. The engine is downloaded
# again only when the pinned version differs from the unpacked one, and the agent note is
# re-applied. Refresh never touches the layout clone and never runs files-drag's installer.
# shellcheck disable=SC2154  # the ENGINE_ASSET_*/ENGINE_EXEC_* names are lib.sh's pinned constants

test_refresh_reapplies_the_block_beside_files_drag() {
  new_home
  with_files_drag_patch
  local drag_main drag_anchor_before drag_insert_before
  drag_main=$(cksum "$(clone_dir)/main.js")
  # files-drag's two lines as they are BEFORE the refresh: the refresh must hand them back byte
  # for byte. Captured here, not after the run (a line compared with itself always matches), and
  # as the whole line the clone holds — the anchor is indented in the clone, so an exact match of
  # the bare constant finds nothing before or after and compares two empties.
  drag_anchor_before=$(grep -F -- "$DRAG_ANCHOR" "$(clone_dir)/main.js")
  drag_insert_before=$(grep -xF -- "$DRAG_INSERT" "$(clone_dir)/main.js")
  [ -n "$drag_anchor_before" ] && [ -n "$drag_insert_before" ] || fail "expected files-drag's two lines in the clone before the refresh"

  run_install refresh
  assert_status 0

  # The block, its import line and the sibling modules are there, exactly as install writes them.
  assert_patched_mod
  assert_modules
  assert_note_once
  assert_shown my-layout

  # files-drag's two lines are the same bytes as before the refresh (its whole patch), and no
  # clone was re-created for it.
  [ "$(grep -F -- "$DRAG_ANCHOR" "$(clone_dir)/main.js")" = "$drag_anchor_before" ] || fail "expected files-drag's anchor line to be byte-identical to the line before the refresh"
  [ "$(grep -xF -- "$DRAG_INSERT" "$(clone_dir)/main.js")" = "$drag_insert_before" ] || fail "expected files-drag's insert line to be byte-identical to the line before the refresh"
  assert_drag_intact
  assert_stub_calls 'do mod.clone' 0
  assert_stub_calls 'do layout.clone' 0

  # The mod was written (the clone changed), Herdr checked it.
  [ "$(cksum "$(clone_dir)/main.js")" != "$drag_main" ] || fail "expected the clone to be patched"
  assert_stub_calls 'check' 1
  assert_nothing_stashed
  assert_no_leftover_temp_files
}


test_refresh_of_an_installed_home_changes_nothing_when_everything_is_in_place() {
  new_home
  engine_fixture_setup macos-arm64
  run_install install
  assert_status 0
  stub_log_clear
  local before
  before=$(snapshot)

  run_install refresh
  assert_status 0
  [ "$(snapshot)" = "$before" ] || fail "expected the home to be byte-identical after the refresh"
  assert_stdout "skipping the download"
  # No clones, no switches: only the check and the status ran.
  assert_stub_calls 'do mod.clone' 0
  assert_stub_calls 'do layout.clone' 0
  assert_stub_calls 'do layout.switch' 0
}


test_refresh_repairs_a_hand_edited_region_and_rewrites_the_modules() {
  new_home
  run_install install
  assert_status 0
  # A balanced region missing its hook line: install would report "already installed" (the counts
  # all match), but the panel would be broken — refresh re-applies the block as install writes it.
  local line
  line=$(grep -nF -- "$HOOK_SHOW" "$(clone_dir)/main.js" | cut -d: -f1)
  sed "${line}d" "$(clone_dir)/main.js" > "$TEST_ROOT/main.js" && mv "$TEST_ROOT/main.js" "$(clone_dir)/main.js"
  printf 'not the glue module\n' > "$(clone_dir)/plantuml-preview.js"
  stub_log_clear

  run_install refresh
  assert_status 0
  assert_patched_mod # every hook line back, exactly where install puts it
  assert_modules # the sibling modules are the plugin's current sources again
  assert_stub_calls 'do mod.clone' 0
}

# stale_standalone_home: a hand-cloned, hand-staled home — the clone lost one anchor line (the state
# of a clone made by an older Herdr), no other plugin's block, the layout clone points at my-files.
stale_standalone_home() {
  new_home
  hand_clone_mod
  hand_clone_layout
  stub_show my-layout
  local line file
  file="$(clone_dir)/main.js"
  line=$(grep -nF -- "$ANCHOR_HEADER" "$file" | cut -d: -f1)
  sed "${line}d" "$file" > "$TEST_ROOT/clone.js" && mv "$TEST_ROOT/clone.js" "$file"
  stub_log_clear
}

test_refresh_recreates_a_stale_standalone_clone_from_stock() {
  stale_standalone_home

  run_install refresh
  assert_status 0

  # The clone was re-created from stock (by Herdr) and patched as install patches it.
  assert_stub_calls 'do mod.clone' 1
  assert_patched_mod
  assert_modules
  assert_note_once # the note is re-applied too
  assert_shown my-layout

  # The stale clone was set aside under mods-old/ (outside mods/, which Herdr scans) and carries it.
  local stash
  stash=$(ls -d "$HERDR_APP_HOME/mods-old"/my-files.old-* 2>/dev/null | head -n 1)
  [ -n "$stash" ] || fail "expected the stale clone to be kept under mods-old/"
  assert_whole_line_count "$stash/main.js" "$ANCHOR_HEADER" 0 # the stale one, anchors gone
  assert_stdout "previous clone kept at $stash"
  assert_stdout "re-created from the current stock Files mod"
  assert_no_leftover_temp_files
}

test_refresh_restores_the_previous_clone_when_the_reclone_fails() {
  stale_standalone_home
  local before
  before=$(snapshot)

  STUB_FAIL_CLONE=mod run_install refresh
  assert_nonzero
  assert_out "mod.clone"
  assert_out "rolling back"
  [ "$(snapshot)" = "$before" ] || fail "expected the home to be exactly as before the run"
  assert_whole_line_count "$(clone_dir)/main.js" "$ANCHOR_HEADER" 0 # the stale clone is back
  assert_missing "$(clone_dir)/plantuml-preview.js"
}

test_refresh_restores_the_previous_clone_when_interrupted_during_the_reclone() {
  stale_standalone_home
  local before
  before=$(snapshot)

  STUB_SIGNAL_ON=mod.clone run_install refresh
  assert_nonzero
  assert_out "interrupted"
  [ "$(snapshot)" = "$before" ] || fail "expected the home to be exactly as before the run"
  assert_whole_line_count "$(clone_dir)/main.js" "$ANCHOR_HEADER" 0
}

test_refresh_refuses_a_stale_clone_carrying_files_drag() {
  # Rebuilding a stale clone from stock would drop files-drag's block: refused, nothing written.
  new_home
  with_files_drag_patch
  local line file
  file="$(clone_dir)/main.js"
  line=$(grep -nF -- "$ANCHOR_HEADER" "$file" | cut -d: -f1)
  sed "${line}d" "$file" > "$TEST_ROOT/clone.js" && mv "$TEST_ROOT/clone.js" "$file"
  local before
  before=$(snapshot)

  run_install refresh
  assert_nonzero
  assert_out "clone is stale"
  assert_out "files-drag's refresh"
  assert_out "bash \"$PLUGIN_DIR/install.sh\" refresh"
  assert_out "Nothing was written"
  [ "$(snapshot)" = "$before" ] || fail "expected no file to change"
  assert_drag_intact
}

test_refresh_refuses_a_damaged_block() {
  new_home
  run_install install
  assert_status 0
  # One end line gone: the marked regions are unbalanced (a hand edit; a strip would eat the file).
  local file line
  file="$(clone_dir)/main.js"
  line=$(grep -nF -- "$BLOCK_END" "$file" | head -n 1 | cut -d: -f1)
  sed "${line}d" "$file" > "$TEST_ROOT/main.js" && mv "$TEST_ROOT/main.js" "$file"
  local before
  before=$(snapshot)

  run_install refresh
  assert_nonzero
  assert_out "damaged"
  assert_out "by hand"
  [ "$(snapshot)" = "$before" ] || fail "expected no file to change"
}

test_refresh_refuses_without_a_clone() {
  new_home
  local before
  before=$(snapshot)
  run_install refresh
  assert_nonzero
  assert_out "nothing to refresh, run install first"
  [ "$(snapshot)" = "$before" ] || fail "expected no file to change"
}

test_refresh_refuses_without_a_herdr_window() {
  new_home
  run_install install
  assert_status 0
  rm "$HERDR_APP_HOME/herdr-app.sock" # no window
  local before
  before=$(snapshot)
  run_install refresh
  assert_nonzero
  assert_out "no Herdr window"
  assert_out "open Herdr and re-run"
  [ "$(snapshot)" = "$before" ] || fail "expected no file to change"
}

# --- The engine: downloaded again only when the pinned version differs from the unpacked one -----

test_refresh_skips_the_download_when_the_engine_is_current() {
  new_home
  engine_fixture_setup macos-arm64
  run_install install
  assert_status 0
  : > "$HERDR_APP_HOME/.curl-log"
  local before
  before=$(cksum "$(engine_dir)/$ENGINE_EXEC_macos_arm64")

  run_install refresh
  assert_status 0
  assert_stdout "already unpacked in $(engine_dir), skipping the download"
  [ ! -s "$HERDR_APP_HOME/.curl-log" ] || fail "expected refresh not to download, curl was called: $(curl_log)"
  [ "$(cksum "$(engine_dir)/$ENGINE_EXEC_macos_arm64")" = "$before" ] || fail "expected the unpacked engine to be left alone"
}

test_refresh_downloads_again_when_the_pinned_version_differs() {
  new_home
  engine_fixture_setup macos-arm64
  run_install install
  assert_status 0
  # An older engine is in the folder (a previous install pinned another version).
  write_engine_exec "$(engine_dir)" "$ENGINE_EXEC_macos_arm64" 1.2025.7
  : > "$HERDR_APP_HOME/.curl-log"

  run_install refresh
  assert_status 0
  assert_line_count "$HERDR_APP_HOME/.curl-log" "$(engine_url "$ENGINE_ASSET_macos_arm64")" 1
  local version
  version="$("$(engine_dir)/$ENGINE_EXEC_macos_arm64" -version 2>&1)"
  grep -qF 'PlantUML version 1.2026.10' <<< "$version" || fail "expected the pinned engine to be unpacked, got: $version"
}

test_refresh_downloads_when_the_engine_folder_is_missing() {
  new_home
  engine_fixture_setup macos-arm64
  run_install install
  assert_status 0
  rm -rf "$(engine_dir)" # e.g. a failed download earlier, or a hand deletion
  : > "$HERDR_APP_HOME/.curl-log"

  run_install refresh
  assert_status 0
  assert_exists "$(engine_dir)/$ENGINE_EXEC_macos_arm64"
  assert_line_count "$HERDR_APP_HOME/.curl-log" "$(engine_url "$ENGINE_ASSET_macos_arm64")" 1
  assert_no_staged_engine
}

# PLANTUML_ARCHIVE honors the same up-to-date check a download does: a provisioned folder wins
# over the archive.

test_refresh_skips_the_download_when_the_engine_is_current_even_with_an_archive() {
  new_home
  engine_fixture_setup macos-arm64
  run_install install
  assert_status 0
  : > "$HERDR_APP_HOME/.curl-log"
  local before
  before=$(cksum "$(engine_dir)/$ENGINE_EXEC_macos_arm64")
  # The archive is not even looked at when the folder already holds the pinned version — a missing
  # file here proves it: no warning about it, no unpacking, nothing.
  PLANTUML_ARCHIVE="$TEST_ROOT/never-fetched.zip" run_install refresh
  assert_status 0
  assert_stdout "already unpacked in $(engine_dir), skipping the download"
  assert_no_out "warning"
  [ ! -s "$HERDR_APP_HOME/.curl-log" ] || fail "expected refresh not to download, curl was called: $(curl_log)"
  [ "$(cksum "$(engine_dir)/$ENGINE_EXEC_macos_arm64")" = "$before" ] || fail "expected the unpacked engine to be left alone"
}

test_refresh_uses_the_archive_when_the_pinned_version_differs() {
  new_home
  engine_fixture_setup macos-arm64
  run_install install
  assert_status 0
  # An older engine is in the folder (a previous install pinned another version).
  write_engine_exec "$(engine_dir)" "$ENGINE_EXEC_macos_arm64" 1.2025.7
  : > "$HERDR_APP_HOME/.curl-log"
  local archive="$TEST_ROOT/engine-prefetched.zip"
  engine_prefetched "$archive"
  local before
  before=$(cksum "$archive")

  PLANTUML_ARCHIVE="$archive" run_install refresh
  assert_status 0
  # The pinned engine came from the archive, not from a download.
  local version
  version="$("$(engine_dir)/$ENGINE_EXEC_macos_arm64" -version 2>&1)"
  grep -qF 'PlantUML version 1.2026.10' <<< "$version" || fail "expected the pinned engine to be unpacked, got: $version"
  [ ! -s "$HERDR_APP_HOME/.curl-log" ] || fail "expected refresh not to download, curl was called: $(curl_log)"
  assert_exists "$archive"
  [ "$(cksum "$archive")" = "$before" ] || fail "expected the archive file to be left untouched"
}

test_refresh_stays_installed_when_the_download_fails() {
  new_home
  engine_fixture_setup macos-arm64
  STUB_CURL_ERROR=1 run_install install # no engine yet: the download failed at install time
  assert_status 0
  engine_fixture_wrong_hash # the refresh's download fails its SHA-256 check

  run_install refresh
  assert_status 0
  assert_out "warning"
  assert_out "SHA-256"
  assert_patched_mod # the Files patch stands
  assert_no_engine_leftovers # no half engine, no staged archive
  # A later refresh retries the download.
  STUB_CURL_FILE="$TEST_ROOT/engine-fixture.zip" run_install refresh
  assert_status 0
  assert_exists "$(engine_dir)/$ENGINE_EXEC_macos_arm64"
}

# --- Rollback on failure and interrupt at each write ---------------------------------------------

test_refresh_rolls_back_when_the_check_fails() {
  new_home
  run_install install
  assert_status 0
  printf 'hand edit\n' >> "$(clone_dir)/main.js" # refresh has real work to do
  local before
  before=$(snapshot)

  STUB_FAIL_CHECK=1 run_install refresh
  assert_nonzero
  assert_out "check"
  assert_out "rolling back"
  [ "$(snapshot)" = "$before" ] || fail "expected the home to be exactly as before the run"
  grep -qF 'hand edit' "$(clone_dir)/main.js" || fail "expected the clone to be restored"
}

test_refresh_rolls_back_when_interrupted_at_the_check() {
  new_home
  run_install install
  assert_status 0
  printf 'hand edit\n' >> "$(clone_dir)/main.js"
  local before
  before=$(snapshot)

  STUB_SIGNAL_ON=check run_install refresh
  assert_nonzero
  assert_out "interrupted"
  [ "$(snapshot)" = "$before" ] || fail "expected the home to be exactly as before the run"
  assert_no_leftover_temp_files
}

# home_with_older_modules: an installed home whose clone carries other sibling modules than the
# plugin's — what an earlier version of the plugin shipped (the plugin was updated since). A refresh
# overwrites them; a refresh that fails afterwards must put these back.
home_with_older_modules() {
  new_home
  run_install install
  assert_status 0
  printf 'the glue an earlier version of the plugin shipped\n' > "$(clone_dir)/plantuml-preview.js"
  printf 'the logic an earlier version of the plugin shipped\n' > "$(clone_dir)/plantuml-preview-logic.js"
  stub_log_clear # the status calls are counted per run
}

test_refresh_rolls_back_to_the_installed_modules_when_the_check_fails() {
  home_with_older_modules
  local before
  before=$(snapshot)

  STUB_FAIL_CHECK=1 run_install refresh
  assert_nonzero
  assert_out "rolling back"
  [ "$(snapshot)" = "$before" ] || fail "expected the home to be exactly as before the run"
  assert_no_out "could not restore" # the rollback had a backup for everything it had overwritten
  assert_no_leftover_temp_files
}

test_refresh_rolls_back_to_the_installed_modules_when_interrupted_at_the_final_status() {
  # The final Herdr command of a refresh is its status, after the check: every write is done by then.
  home_with_older_modules
  local before
  before=$(snapshot)

  STUB_SIGNAL_ON='status@2' run_install refresh
  assert_nonzero
  assert_out "interrupted"
  [ "$(snapshot)" = "$before" ] || fail "expected the home to be exactly as before the run"
  assert_no_out "could not restore"
  assert_no_leftover_temp_files
}

# stale_standalone_home_with_modules: a stale standalone clone that still carries the sibling
# modules (installed by an earlier version of the plugin, then Herdr was updated). Its refresh
# re-creates the clone and sets the old one aside whole; a refresh that fails afterwards must bring
# that old clone back as it was, its own modules included.
stale_standalone_home_with_modules() {
  stale_standalone_home
  printf 'the glue an earlier version of the plugin shipped\n' > "$(clone_dir)/plantuml-preview.js"
  printf 'the logic an earlier version of the plugin shipped\n' > "$(clone_dir)/plantuml-preview-logic.js"
}

test_refresh_restores_the_stale_clone_with_its_modules_when_the_reclone_check_fails() {
  stale_standalone_home_with_modules
  local before
  before=$(snapshot)

  STUB_FAIL_CHECK=1 run_install refresh
  assert_nonzero
  assert_out "rolling back"
  [ "$(snapshot)" = "$before" ] || fail "expected the home to be exactly as before the run"
  assert_whole_line_count "$(clone_dir)/main.js" "$ANCHOR_HEADER" 0 # the stale clone is back
  grep -qF 'earlier version of the plugin shipped' "$(clone_dir)/plantuml-preview.js" \
    || fail "expected the stale clone's own modules to be back"
  assert_no_leftover_temp_files
}

test_refresh_restores_the_stale_clone_with_its_modules_when_interrupted_at_the_final_status() {
  stale_standalone_home_with_modules
  local before
  before=$(snapshot)

  STUB_SIGNAL_ON='status@2' run_install refresh
  assert_nonzero
  assert_out "interrupted"
  [ "$(snapshot)" = "$before" ] || fail "expected the home to be exactly as before the run"
  assert_whole_line_count "$(clone_dir)/main.js" "$ANCHOR_HEADER" 0
  grep -qF 'earlier version of the plugin shipped' "$(clone_dir)/plantuml-preview-logic.js" \
    || fail "expected the stale clone's own modules to be back"
  assert_no_leftover_temp_files
}

test_refresh_reapplies_the_note() {
  new_home
  run_install install
  assert_status 0
  rm -f "$(notes_file)" # the note was removed by hand meanwhile
  stub_log_clear

  run_install refresh
  assert_status 0
  assert_note_once
  assert_stdout "appended the note to $(notes_file)"
}

test_refresh_reapplies_the_block_on_a_fresh_standalone_clone() {
  # No trace of this plugin in the clone yet (e.g. it was hand-cloned, or uninstall removed the
  # block beside another plugin earlier): refresh applies the block and the modules as install does.
  new_home
  hand_clone_mod
  hand_clone_layout
  stub_show my-layout
  stub_log_clear

  run_install refresh
  assert_status 0
  assert_patched_mod
  assert_modules
  assert_note_once
  assert_stub_calls 'do mod.clone' 0
  assert_nothing_stashed
}
