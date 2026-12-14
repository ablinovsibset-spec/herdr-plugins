# Tests of what the plugin's earlier versions left behind — the status-bar install (mods/my-workspace-status,
# a clone of the stock workspace-status mod, and a layout block pointing at it) — and how every mode
# retires it: install and refresh keep the old clone under mods-old/, uninstall deletes it, a failure
# puts it all back. And of the note such a version wrote.

# with_legacy_clone: the status-bar clone alone, without a layout block at it.
with_legacy_clone() {
  mkdir -p "$(legacy_dir)"
  cp "$FIXTURES/legacy-status-bar-main.js" "$(legacy_dir)/main.js"
  cp "$FIXTURES/legacy-status-bar-mod.json" "$(legacy_dir)/mod.json"
}

test_install_retires_the_status_bar_clone_and_keeps_it_under_mods_old() {
  new_home
  run_install install
  assert_status 0
  with_legacy_status_bar
  local legacy_before
  legacy_before=$(cksum < "$(legacy_dir)/main.js")
  run_install install
  assert_status 0
  assert_legacy_gone
  # Kept, not deleted: the working clone of the earlier version, under mods-old/ (outside mods/).
  local stash
  stash=$(legacy_stash_path)
  [ "$(cksum < "$stash/main.js")" = "$legacy_before" ] || fail "expected the retired clone to be kept as it was"
  assert_stdout "retired the status-bar install of an earlier version"
  assert_stdout "kept at $stash"
  # The layout block points at the stock mod again; the pane-header edit is still there.
  assert_line_count "$(layout_file)" "$LEGACY_STOCK" 1
  assert_patched_layout
  assert_installed
  # A re-run has nothing left to retire and changes nothing.
  local before
  before=$(snapshot)
  run_install install
  assert_status 0
  assert_stdout "already installed"
  assert_no_stdout "retired"
  [ "$(snapshot)" = "$before" ] || fail "expected a re-run to change no file"
}

test_install_retires_the_status_bar_clone_on_top_of_a_finished_install_without_switching_the_layout() {
  # Everything of this version is in place and the user is on main by hand: retiring the old clone
  # is work (not "already installed"), but it is no reason to switch the layout.
  new_home
  run_install install
  assert_status 0
  with_legacy_clone
  stub_show main
  local layout_before
  layout_before=$(cksum "$(layout_file)")
  run_install install
  assert_status 0
  assert_no_stdout "already installed"
  assert_no_stdout "installed:"
  assert_stdout "retired the status-bar clone of an earlier version"
  assert_missing "$(legacy_dir)"
  assert_exists "$(legacy_stash_path)/main.js"
  [ "$(cksum "$(layout_file)")" = "$layout_before" ] || fail "expected the layout clone to be left alone"
  assert_shown main
  assert_stub_calls 'do layout.switch' 0
}

test_refresh_retires_the_status_bar_clone_too() {
  new_home
  run_install install
  assert_status 0
  with_legacy_status_bar
  run_install refresh
  assert_status 0
  assert_legacy_gone
  legacy_stash_path > /dev/null
  stash_path > /dev/null # the previous pane-header clone is kept as well
  assert_line_count "$(layout_file)" "$LEGACY_STOCK" 1
  assert_patched_layout
  assert_no_leftover_temp_files
}

test_uninstall_deletes_the_status_bar_clone_and_returns_its_layout_block() {
  new_home
  run_install install
  assert_status 0
  with_legacy_status_bar
  run_install uninstall
  assert_status 0
  assert_legacy_gone
  # Deleted, not kept: uninstall leaves nothing of the plugin, of whichever version.
  assert_nothing_stashed
  assert_line_count "$(layout_file)" "$LEGACY_STOCK" 1
  assert_line_count "$(layout_file)" "$LAYOUT_ANCHOR" 1
  assert_stdout "uninstalled"
  assert_stdout "status-bar install of an earlier version is gone"
  assert_no_leftover_temp_files
}

test_uninstall_removes_a_lone_status_bar_clone() {
  # The plugin of this version was never installed here (or is long gone): the old clone still goes.
  new_home
  with_legacy_clone
  run_install uninstall
  assert_status 0
  assert_missing "$(legacy_dir)"
  assert_no_stdout "nothing to uninstall"
  assert_nothing_stashed
}

test_install_rolls_back_when_retiring_failed_later() {
  # The old clone was moved and the layout block returned, then Herdr's check fails: both come back.
  new_home
  hand_clone_layout
  with_legacy_status_bar
  local before
  before=$(snapshot)
  STUB_FAIL_CHECK=1 run_install install
  assert_nonzero
  assert_out "rolling back"
  [ "$(snapshot)" = "$before" ] || fail "expected the home to be exactly as before the run"
  assert_exists "$(legacy_dir)/main.js"
  assert_line_count "$(layout_file)" "$LEGACY_ANCHOR" 1
  assert_nothing_stashed
  assert_no_leftover_temp_files
}

test_uninstall_rolls_back_when_retiring_failed_later() {
  new_home
  run_install install
  assert_status 0
  with_legacy_status_bar
  local before
  before=$(snapshot)
  STUB_FAIL_STATUS_AT=2 run_install uninstall # 1: pre-flight, 2: the status at the end
  assert_nonzero
  assert_out "rolling back"
  [ "$(snapshot)" = "$before" ] || fail "expected the home to be exactly as before the run"
  assert_exists "$(legacy_dir)/main.js"
  assert_line_count "$(layout_file)" "$LEGACY_ANCHOR" 1
  assert_installed
  assert_no_leftover_temp_files
}

test_install_replaces_the_note_of_an_earlier_version() {
  # The earlier version wrote its own block between the same markers: it is replaced by this
  # version's text, once, and the rest of the file (another plugin's block) stays as it was.
  new_home
  with_files_drag_note
  cat <<'EOF' >> "$(notes_file)"
<!-- branch-switch start -->
## Status bar: click the branch name to switch branches (branch-switch)

- `mods/my-workspace-status` is a clone of the stock `workspace-status` mod.
<!-- branch-switch end -->
EOF
  local files_drag_block
  files_drag_block=$(files_drag_note_text)
  run_install install
  assert_status 0
  local notes
  notes=$(notes_file)
  assert_note_once
  grep -qF 'mods/my-sheet-pane' "$notes" || fail "expected this version's note"
  [ "$(cat "$(notes_file)" | sed -n '1,5p')" = "$files_drag_block" ] || fail "expected the files-drag block to stay at the top, as it was"
  # A re-run finds this version's text and never touches the file again.
  local before
  before=$(cksum "$(notes_file)")
  run_install install
  assert_status 0
  [ "$(cksum "$(notes_file)")" = "$before" ] || fail "expected a re-run to change no file"
}

test_install_leaves_a_note_it_cannot_find_the_end_of() {
  # A block of ours without its end marker is a person's to remove: said so, the install stays.
  new_home
  cat <<'EOF' > "$(notes_file)"
<!-- branch-switch start -->
## A block somebody cut short
EOF
  local before
  before=$(cksum "$(notes_file)")
  run_install install
  assert_status 0
  assert_out "the note is left as it is"
  [ "$(cksum "$(notes_file)")" = "$before" ] || fail "expected the notes to be left alone"
  assert_plugin_files
  assert_keys_binding
  assert_line_count "$(notes_file)" "$NOTE_START" 1 # the unfinished block, nothing more
}
