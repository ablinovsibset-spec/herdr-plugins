# Tests of install.sh on a stock home and on an already installed one.

test_install_creates_patched_clones_and_shows_them() {
  new_home
  run_install install
  assert_status 0

  # The mod clone: Herdr's own clone (asset paths rewritten, provenance recorded) plus the drag source.
  assert_patched_mod
  assert_line_count "$HERDR_APP_HOME/mods/my-files/main.js" 'svg(`mods/my-files/chevron-${open ? "down" : "right"}.svg`)' 1
  assert_line_count "$HERDR_APP_HOME/mods/my-files/main.js" 'svg(`mods/my-files/${entry.dir ? "folder" : "file"}.svg`)' 1
  assert_line_count "$HERDR_APP_HOME/mods/my-files/main.js" 'mods/files/' 0
  assert_line_count "$HERDR_APP_HOME/mods/my-files/main.js" '.on_click((_e, cx) => { this.show(null); cx.notify(); })' 1
  assert_line_count "$HERDR_APP_HOME/mods/my-files/mod.json" '"cloned_from"' 1

  # The layout clone: the Files block points at my-files, the block keeps its id, provenance recorded.
  assert_patched_layout
  assert_line_count "$HERDR_APP_HOME/layouts/my-layout.json" '"cloned_from"' 1
  assert_line_count "$HERDR_APP_HOME/layouts/my-layout.json" '"mod": "changes"' 1

  # The stock files are byte-identical.
  cmp "$FIXTURES/mod-main.js" "$HERDR_APP_HOME/mods/files/main.js" || fail "stock mod was modified"
  cmp "$FIXTURES/layout-main.json" "$HERDR_APP_HOME/layouts/main.json" || fail "stock layout was modified"

  # Herdr's own mod check passed and the status was shown.
  assert_stdout "check passed"
  assert_stdout "mods/my-files"
  assert_stdout '"errors": []'

  # The cloned layout is shown and the agent note was written once.
  assert_shown my-layout
  assert_note_once
  grep -qF 'refresh' "$HERDR_APP_HOME/AGENTS.local.md" || fail "expected the note to mention refresh"
}

test_install_runs_from_any_directory_without_executable_bit() {
  new_home
  local copy="$TEST_ROOT/plugin/install.sh"
  mkdir -p "$TEST_ROOT/plugin"
  cp "$SCRIPT" "$copy" && chmod -x "$copy"
  [ ! -x "$copy" ] || fail "expected the copied script to have no executable bit"
  mkdir -p "$TEST_ROOT/somewhere/else"
  OUT="$TEST_ROOT/stdout"; ERR="$TEST_ROOT/stderr"
  (cd "$TEST_ROOT/somewhere/else" && bash "$copy" install) >"$OUT" 2>"$ERR"
  STATUS=$?
  assert_status 0
  assert_patched_mod
  assert_patched_layout
  assert_shown my-layout
  # The script finds itself where it is, not where it was run from: the note names the copy.
  local copy_dir
  copy_dir=$(cd "$TEST_ROOT/plugin" && pwd)
  grep -qF "bash \"$copy_dir/install.sh\"" "$HERDR_APP_HOME/AGENTS.local.md" || fail "expected the note to name the copy at \"$copy_dir/install.sh\""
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
  assert_stdout "check passed"
  assert_stdout "mods/my-files"
  assert_stdout '"layout": "main"'
}
