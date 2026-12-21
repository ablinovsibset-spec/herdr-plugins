# Tests of the scan's shipped-layout side: a layout Herdr ships (no cloned_from) whose
# link_handlers has file-link mods gets the note that Herdr adds the mod itself at the next start
# and that the order must be checked then — the paste-able hint is for a personal layout, where
# "put it first" is actionable. A shipped layout the person has a copy of is skipped: the copy is
# scanned instead.

test_install_says_herdr_adds_the_mod_to_a_shipped_layout_at_the_next_start() {
  new_home
  seed_mod editor-links with
  write_layout main '["editor-links"]' "" # no cloned_from: what Herdr ships
  run_install install
  assert_status 0
  assert_stdout 'main is a layout Herdr ships'
  assert_stdout "$SHIPPED_MARKER"
  assert_stdout 'at the next start'
  assert_stdout 'the order must be checked then'
  # The competitors are named, the hint's sentence is not printed, and there is no line to paste.
  assert_stdout '(the file-link mods listed there: editor-links)'
  assert_no_stdout "$HINT_MARKER"
  assert_no_sentence "$PASTE_LINE"
}

test_install_skips_a_shipped_layout_that_has_a_personal_copy() {
  new_home
  seed_mod editor-links with
  write_layout main '["editor-links"]' ""         # shipped, and listed there
  write_layout my-layout '["editor-links", "link-to-editor"]' main # the person's copy of it
  run_install install
  assert_status 0
  # The copy is scanned (the hint fires for it); the shipped original is not (no note, and the
  # sentence appears exactly once).
  assert_sentence "$(fixture_sentence "$(grep -F $'editor-links\tlink-to-editor' "$ORDER_FIXTURE" | head -n 1)")"
  assert_no_stdout "$SHIPPED_MARKER"
  local count
  count=$(grep -cF "$PASTE_LINE" "$OUT") || true
  [ "$count" -eq 1 ] || fail "expected one hint block for the personal layout, found $count"
}

test_install_prints_nothing_for_a_shipped_layout_without_link_handlers() {
  # The stock home: Herdr ships its main layout without a root link_handlers at all.
  new_home
  write_layout main "" ""
  run_install install
  assert_status 0
  assert_no_stdout "$HINT_MARKER"
  assert_no_stdout "$SHIPPED_MARKER"
  assert_no_sentence "$PASTE_LINE"
}
