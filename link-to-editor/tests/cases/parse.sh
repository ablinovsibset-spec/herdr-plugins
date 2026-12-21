# Tests of the layout parsing itself, at the shapes a person's home actually holds: Herdr
# re-serialises cloned layouts pretty-printed, but a hand-edited layout can be one long line, and a
# layout's blocks can carry a "link_handlers" of their own (or a string that merely looks like one)
# deeper down. Only the root field decides; the scan must not be fooled.

test_the_scan_reads_a_compact_one_line_layout() {
  new_home
  seed_mod editor-links with
  printf '{"cloned_from":{"name":"main","version":"0.1.21"},"id":"root","link_handlers":["editor-links","link-to-editor"],"children":[]}\n' \
    > "$(layout_file my-layout)"
  run_install install
  assert_status 0
  assert_sentence "$(fixture_sentence "$(grep -F $'editor-links\tlink-to-editor' "$ORDER_FIXTURE" | head -n 1)")"
}

test_the_scan_ignores_a_link_handlers_nested_in_a_block() {
  new_home
  seed_mod editor-links with
  # A decoy "link_handlers" inside a block's props — one before the root field, one after it, and a
  # root-level string that contains the whole shape — none of it is the root field.
  write_layout my-layout '["editor-links", "link-to-editor"]' main
  awk '
    { print }
    /"children": \[\]/ {
      sub(/"children": \[\]/, "\
\"children\": [ { \"id\": \"block\", \"type\": \"block\", \"content\": { \"mod\": \"sheet-tabs\", \
\"props\": { \"note\": \"the { \\\"link_handlers\\\": [\\\"decoy\\\"] } text\" } } },\
{ \"id\": \"deep\", \"content\": { \"link_handlers\": [\"decoy\"] } } ]")
    }' "$(layout_file my-layout)" > "$TEST_ROOT/layout.json" && mv "$TEST_ROOT/layout.json" "$(layout_file my-layout)"
  run_install install
  assert_status 0
  # The hint names the root field's editor-links only; no decoy anywhere.
  assert_sentence "$(fixture_sentence "$(grep -F $'editor-links\tlink-to-editor' "$ORDER_FIXTURE" | head -n 1)")"
  assert_no_stdout 'decoy'
  assert_no_stdout "$SHIPPED_MARKER"
}
