# Tests of the layout scan at the end of install: the order hint when a file-link mod stands ahead
# of link-to-editor in a personal layout's link_handlers, and silence otherwise. The wording is the
# shared fixture's (tests/fixtures/order-hint.tsv, the same file the logic suite pins orderHint()'s
# return against) — the installer's sentence never drifts from orderHint()'s.

# The fixture's sentence cases: a personal layout whose root link_handlers is exactly the case's
# names (every other name seeded as a mod with a file rule), install — the installer prints the
# fixture's sentence, letter for letter, then the line to paste to the person's agent.
test_scan_prints_the_sentence_the_shared_fixture_pins() {
  local line names sentence count
  while IFS= read -r line; do
    names=$(fixture_names_as_input "$line")
    sentence=$(fixture_sentence "$line")
    [ "$sentence" = "-" ] && continue
    new_home
    seed_fixture_mods "$line"
    write_layout my-layout "$(fixture_case_names "$line")" main
    run_install install
    assert_status 0
    assert_sentence "$sentence"
    assert_sentence "$PASTE_LINE"
    # One layout, one hint: the block appears exactly once.
    count=$(grep -cxF -- "$sentence" "$OUT") || true
    [ "$count" -eq 1 ] || fail "expected the hint exactly once for [$names], found $count"
  done < <(fixture_lines)
}

# The fixture's null cases: the mod stands first (or alone) — nothing is printed, even though the
# mods named there have file rules.
test_scan_prints_nothing_where_the_fixture_says_null() {
  local line
  while IFS= read -r line; do
    [ "$(fixture_sentence "$line")" = "-" ] || continue
    new_home
    seed_fixture_mods "$line"
    write_layout my-layout "$(fixture_case_names "$line")" main
    run_install install
    assert_status 0
    assert_no_stdout "$HINT_MARKER"
    assert_no_sentence "$PASTE_LINE"
  done < <(fixture_lines)
}

# A layout without the field: nothing is printed (the shipped main layout's shape).
test_scan_prints_nothing_for_a_layout_without_link_handlers() {
  new_home
  seed_mod editor-links with
  write_layout my-layout "" main
  run_install install
  assert_status 0
  assert_no_stdout "$HINT_MARKER"
  assert_no_sentence "$PASTE_LINE"
}

# The file-rules side of the hint: a mod ahead of link-to-editor whose mod.json has link_handlers
# but no file rule — a URL-only mod never competes for file links (link.js's hasFileRules) — and a
# name whose mod is not installed at all. Neither is a file-link mod; neither is named.
test_scan_ignores_entries_that_are_not_file_link_mods() {
  new_home
  seed_mod url-only without
  write_layout my-layout '["url-only", "ghost-mod", "link-to-editor"]' main
  run_install install
  assert_status 0
  assert_no_stdout "$HINT_MARKER"
  assert_no_sentence "$PASTE_LINE"
}
