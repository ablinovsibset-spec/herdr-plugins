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

  # The stock sources are untouched (Herdr rewrites them on every start).
  [ "$(cksum "$HERDR_APP_HOME/mods/files/main.js")" = "$stock_mod" ] || fail "expected the stock mod to be untouched"
  [ "$(cksum "$HERDR_APP_HOME/layouts/main.json")" = "$stock_layout" ] || fail "expected the stock layout to be untouched"
  assert_nothing_stashed
  assert_no_leftover_temp_files

  # Herdr's own check of the clone and its status were shown.
  assert_stub_calls 'check' 1
  assert_stdout '"errors": []'
}
