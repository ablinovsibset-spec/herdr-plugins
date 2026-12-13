# Tests of anchor validation: the script must refuse, naming the file and the reason, before creating anything.
# The stock files in the test home are edited to simulate a Herdr update that moved an anchor.

assert_nothing_created() {
  assert_missing "$(clone_dir)"
  assert_missing "$(layout_file)"
  assert_missing "$(notes_file)"
  assert_keys_unchanged
  assert_nothing_stashed
  assert_shown main
  assert_no_leftover_temp_files
}

test_install_refuses_when_the_import_anchor_is_missing() {
  new_home
  corrupt_stock import remove
  local before
  before=$(snapshot)
  run_install install
  assert_nonzero
  assert_out "$HERDR_APP_HOME/mods/spaces/main.js"
  assert_out "anchor not found"
  [ "$(snapshot)" = "$before" ] || fail "expected no file to change"
  assert_nothing_created
}

test_install_refuses_when_the_import_anchor_is_not_unique() {
  new_home
  corrupt_stock import twice
  local before
  before=$(snapshot)
  run_install install
  assert_nonzero
  assert_out "$HERDR_APP_HOME/mods/spaces/main.js"
  assert_out "anchor found 2 times"
  [ "$(snapshot)" = "$before" ] || fail "expected no file to change"
  assert_nothing_created
}

test_install_refuses_when_the_plus_anchor_is_missing() {
  new_home
  corrupt_stock plus remove
  local before
  before=$(snapshot)
  run_install install
  assert_nonzero
  assert_out "$HERDR_APP_HOME/mods/spaces/main.js"
  assert_out "anchor not found"
  [ "$(snapshot)" = "$before" ] || fail "expected no file to change"
  assert_nothing_created
}

test_install_refuses_when_the_plus_anchor_is_not_unique() {
  new_home
  corrupt_stock plus twice
  local before
  before=$(snapshot)
  run_install install
  assert_nonzero
  assert_out "$HERDR_APP_HOME/mods/spaces/main.js"
  assert_out "anchor found 2 times"
  [ "$(snapshot)" = "$before" ] || fail "expected no file to change"
  assert_nothing_created
}

test_install_reports_when_the_layout_references_neither_renderer() {
  # A stock main layout with no spaces sidebar at all: with both renderers now patchable, this is the
  # "neither renderer" case of issue #8 — no anchor to lose, so nothing is refused; the install says
  # clearly that the sidebar was not patched and succeeds. The cmd-n flow of issue #9 still installs.
  new_home
  corrupt_stock layout remove
  run_install install
  assert_status 0
  assert_out "not patched"
  assert_out "$HERDR_APP_HOME/layouts/main.json"
  assert_out "installed regardless"
  # No sidebar piece was created: no renderer clone, no layout clone, no switch.
  assert_missing "$(clone_dir)"
  assert_missing "$(layout_file)"
  assert_stub_calls 'do mod.clone' 0
  assert_stub_calls 'do layout.clone' 0
  assert_stub_calls 'do layout.switch' 0
  assert_shown main
  # The hotkey flow is installed: the overlay mod, the cmd-n binding, the note.
  assert_overlay_mod
  assert_keys_cmd_n_ours
  assert_note_once
}

test_install_refuses_when_the_layout_anchor_is_not_unique() {
  new_home
  corrupt_stock layout twice
  local before
  before=$(snapshot)
  run_install install
  assert_nonzero
  assert_out "$HERDR_APP_HOME/layouts/main.json"
  assert_out "anchor found 2 times"
  [ "$(snapshot)" = "$before" ] || fail "expected no file to change"
  assert_nothing_created
}

test_install_refuses_when_the_sheet_sequence_anchor_is_missing() {
  # The sheet-side spaces-part block is anchored as the three-line "mod"/"props"/"part" sequence (the
  # "mod" line alone appears once per part). A layout whose "part" line moved (a Herdr update, or a
  # hand-edited layout) has the reference but not the anchor: refuse, nothing created.
  new_sheet_home
  corrupt_stock sheet-part remove
  local before
  before=$(snapshot)
  run_install install
  assert_nonzero
  assert_out "$HERDR_APP_HOME/layouts/main.json"
  assert_out "anchor not found"
  [ "$(snapshot)" = "$before" ] || fail "expected no file to change"
  assert_nothing_created
}

test_install_refuses_when_the_sheet_sequence_anchor_is_not_unique() {
  new_sheet_home
  corrupt_stock sheet-seq twice
  local before
  before=$(snapshot)
  run_install install
  assert_nonzero
  assert_out "$HERDR_APP_HOME/layouts/main.json"
  assert_out "anchor found 2 times"
  [ "$(snapshot)" = "$before" ] || fail "expected no file to change"
  assert_nothing_created
}

test_install_refuses_when_the_sheet_import_anchor_is_missing() {
  new_sheet_home
  corrupt_stock sheet-import remove
  local before
  before=$(snapshot)
  run_install install
  assert_nonzero
  assert_out "$HERDR_APP_HOME/mods/sheet-side/main.js"
  assert_out "anchor not found"
  [ "$(snapshot)" = "$before" ] || fail "expected no file to change"
  assert_nothing_created
}

test_install_refuses_when_the_sheet_plus_anchor_is_not_unique() {
  new_sheet_home
  corrupt_stock sheet-plus twice
  local before
  before=$(snapshot)
  run_install install
  assert_nonzero
  assert_out "$HERDR_APP_HOME/mods/sheet-side/main.js"
  assert_out "anchor found 2 times"
  [ "$(snapshot)" = "$before" ] || fail "expected no file to change"
  assert_nothing_created
}

test_install_refuses_when_the_stock_mod_already_has_the_edit() {
  # A Herdr update that ships the folder picker itself: the stock has the edit and no longer the
  # stock click handler. The script stops with its anchor message before creating anything.
  new_home
  cp "$PLUGIN_DIR/reference/spaces.main.js" "$HERDR_APP_HOME/mods/spaces/main.js"
  local before
  before=$(snapshot)
  run_install install
  assert_nonzero
  assert_out "$HERDR_APP_HOME/mods/spaces/main.js"
  assert_out "anchor not found"
  assert_no_out "layout.clone"
  [ "$(snapshot)" = "$before" ] || fail "expected no file to change"
  assert_nothing_created
}
