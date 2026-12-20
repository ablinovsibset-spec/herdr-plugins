# Tests of rollback: when a write or a Herdr command fails midway, the home must be exactly as before
# the run — Herdr keeps working on the last working version, and files-drag's patch never regresses.

test_install_rolls_back_when_the_mod_clone_fails_after_nothing() {
  new_home
  local before
  before=$(snapshot)
  STUB_FAIL_CLONE=mod run_install install
  assert_nonzero
  assert_out "mod.clone"
  [ "$(snapshot)" = "$before" ] || fail "expected the home to be exactly as before the run"
  assert_missing "$(clone_dir)"
  assert_missing "$(layout_file)"
  assert_missing "$HERDR_APP_HOME/AGENTS.local.md"
  assert_shown main
}

test_install_rolls_back_when_the_layout_clone_fails_after_the_mod_clone() {
  new_home
  local before
  before=$(snapshot)
  STUB_FAIL_CLONE=layout run_install install
  assert_nonzero
  assert_out "layout.clone"
  [ "$(snapshot)" = "$before" ] || fail "expected the home to be exactly as before the run"
  assert_missing "$(clone_dir)"
  assert_shown main
}

test_install_rolls_back_when_the_mod_check_fails_after_patching_in_place() {
  new_home
  local before
  before=$(snapshot)
  STUB_FAIL_CHECK=1 run_install install # the clones are in place and patched when Herdr's check runs
  assert_nonzero
  assert_out "check"
  assert_out "mods/my-files"
  assert_out "rolling back"
  [ "$(snapshot)" = "$before" ] || fail "expected the home to be exactly as before the run"
  assert_missing "$(clone_dir)"
  assert_missing "$(layout_file)"
  assert_missing "$HERDR_APP_HOME/AGENTS.local.md"
  assert_shown main
}

test_install_rolls_back_beside_files_drag_without_touching_drag() {
  new_home
  with_files_drag_patch
  local before
  before=$(snapshot)
  STUB_FAIL_CHECK=1 run_install install # patched in place next to drag's line, then undone
  assert_nonzero
  assert_out "rolling back"
  [ "$(snapshot)" = "$before" ] || fail "expected the home to be exactly as before the run"
  assert_drag_intact # files-drag's patch is back, byte for byte
  assert_missing "$(clone_dir)/plantuml-preview.js"
  assert_missing "$(clone_dir)/plantuml-preview-logic.js"
}

test_install_rolls_back_when_switching_the_layout_fails() {
  new_home
  hand_clone_mod
  hand_clone_layout
  stub_show main # the user is on the stock layout: the install must switch at the end
  local before
  before=$(snapshot)
  STUB_FAIL_SWITCH=1 run_install install
  assert_nonzero
  assert_out "layout.switch"
  [ "$(snapshot)" = "$before" ] || fail "expected the home to be exactly as before the run"
  assert_shown main
}
