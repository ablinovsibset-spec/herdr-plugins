# Tests of anchor validation: the three whole-line anchors are checked against the clone that is
# actually there (never against the stock source alone) before anything is written; a clone without
# them is stale and the message names the command that rebuilds it. The stock anchors are checked
# before Herdr is asked to clone.

# clone_without_anchor WHICH: hand-clone the mod, then remove one anchor line from THE CLONE (the
# stock source keeps it — the state of a clone made by an older Herdr). WHICH: show, header, content.
clone_without_anchor() {
  hand_clone_mod
  local line file
  file="$(clone_dir)/main.js"
  case "$1" in
    show) line=$(grep -nF -- "$ANCHOR_SHOW" "$file" | cut -d: -f1) ;;
    header) line=$(grep -nF -- "$ANCHOR_HEADER" "$file" | cut -d: -f1) ;;
    content) line=$(grep -nF -- "$ANCHOR_CONTENT" "$file" | cut -d: -f1) ;;
  esac
  sed "${line}d" "$file" > "$TEST_ROOT/clone.js" && mv "$TEST_ROOT/clone.js" "$file"
  case "$1" in
    show) assert_whole_line_count "$file" "$ANCHOR_SHOW" 0 ;;
    header) assert_whole_line_count "$file" "$ANCHOR_HEADER" 0 ;;
    content) assert_whole_line_count "$file" "$ANCHOR_CONTENT" 0 ;;
  esac
}

# assert_one_refusal: the run refused with exactly one `install.sh: error:` line — a refusal is one
# message, never a second one printed by the way out.
assert_one_refusal() {
  local n
  n=$(grep -c '^install.sh: error: ' "$ERR") || true
  [ "$n" -eq 1 ] || fail "expected exactly one error line, got $n: $(cat "$ERR")"
}

# assert_stale_clone_refused: the run fails before anything is written, naming the refresh command.
assert_stale_clone_refused() {
  local before
  before=$(snapshot)
  run_install install
  assert_nonzero
  assert_out "anchor not found in"
  assert_out "clone is stale"
  assert_out "bash \"$PLUGIN_DIR/install.sh\" refresh"
  assert_out "Nothing was patched"
  assert_one_refusal
  [ "$(snapshot)" = "$before" ] || fail "expected no file to change"
}

test_install_refuses_a_clone_missing_the_show_anchor() {
  new_home
  clone_without_anchor show
  hand_clone_layout
  assert_stale_clone_refused
}

test_install_refuses_a_clone_missing_the_header_anchor() {
  new_home
  clone_without_anchor header
  hand_clone_layout
  assert_stale_clone_refused
}

test_install_refuses_a_clone_missing_the_content_anchor() {
  new_home
  clone_without_anchor content
  hand_clone_layout
  assert_stale_clone_refused
}

test_install_refuses_a_clone_missing_the_herdr_import_anchor() {
  # A clone made by an older Herdr may not even have the herdr import line the hook's import
  # anchors on: stale, nothing written, the refresh command named.
  new_home
  hand_clone_mod
  sed '/^import { spaces, panes, focused/d' "$(clone_dir)/main.js" \
    > "$TEST_ROOT/clone.js" && mv "$TEST_ROOT/clone.js" "$(clone_dir)/main.js"
  hand_clone_layout
  assert_stale_clone_refused
}

test_install_refuses_a_clone_with_markers_but_without_the_hooks_import() {
  # The three marker regions without the glue import can only be a hand edit: Herdr's own check
  # would pass (the file parses) and the panel would break at the first render. The install refuses
  # and writes nothing.
  new_home
  hand_clone_mod
  hand_clone_layout
  # Hand-apply the markers without the import: patch, then take the hook's import line out again.
  run_install install
  assert_status 0
  local line
  line=$(grep -nF -- "$MOD_INSERT_IMPORT" "$(clone_dir)/main.js" | cut -d: -f1)
  sed "${line}d" "$(clone_dir)/main.js" > "$TEST_ROOT/clone.js" && mv "$TEST_ROOT/clone.js" "$(clone_dir)/main.js"
  local before
  before=$(snapshot)
  run_install install
  assert_nonzero
  assert_out "damaged"
  assert_out "by hand"
  [ "$(snapshot)" = "$before" ] || fail "expected no file to change"
}

test_install_refuses_a_clone_whose_anchor_is_not_unique() {
  new_home
  hand_clone_mod
  printf '%s\n' "$ANCHOR_CONTENT" >> "$(clone_dir)/main.js" # a second content branch (a hand edit)
  hand_clone_layout
  local before
  before=$(snapshot)
  run_install install
  assert_nonzero
  assert_out "anchor found 2 times"
  assert_out "Nothing was patched"
  assert_one_refusal
  [ "$(snapshot)" = "$before" ] || fail "expected no file to change"
}

test_install_checks_the_clone_even_when_the_stock_still_has_the_anchor() {
  # The stock mod has all anchors; only the clone (made by an older Herdr) lost one. The stock
  # source alone must not vouch for the clone.
  new_home
  clone_without_anchor header
  assert_whole_line_count "$HERDR_APP_HOME/mods/files/main.js" "$ANCHOR_HEADER" 1 # the stock still has it
  hand_clone_layout
  assert_stale_clone_refused
}

test_install_refuses_when_a_stock_mod_anchor_is_missing() {
  new_home
  local file line
  file="$HERDR_APP_HOME/mods/files/main.js"
  line=$(grep -nF -- "$ANCHOR_SHOW" "$file" | cut -d: -f1)
  sed "${line}d" "$file" > "$TEST_ROOT/stock.js" && mv "$TEST_ROOT/stock.js" "$file"
  local before
  before=$(snapshot)
  run_install install
  assert_nonzero
  assert_out "$file"
  assert_out "anchor not found"
  assert_out "needs a new anchor"
  assert_one_refusal
  [ "$(snapshot)" = "$before" ] || fail "expected no file to change"
  assert_missing "$(clone_dir)"
  assert_missing "$(layout_file)"
  assert_shown main
}

test_install_refuses_when_the_stock_herdr_import_anchor_is_missing() {
  # The hook's import anchors on the stock herdr import line; without it (a changed stock file) the
  # install refuses before anything is written.
  new_home
  sed '/^import { spaces, panes, focused/d' "$HERDR_APP_HOME/mods/files/main.js" \
    > "$TEST_ROOT/stock.js" && mv "$TEST_ROOT/stock.js" "$HERDR_APP_HOME/mods/files/main.js"
  local before
  before=$(snapshot)
  run_install install
  assert_nonzero
  assert_out "anchor not found in"
  assert_out "needs a new anchor"
  assert_one_refusal
  [ "$(snapshot)" = "$before" ] || fail "expected no file to change"
  assert_missing "$(clone_dir)"
}

test_install_refuses_when_a_stock_mod_anchor_is_not_unique() {
  new_home
  local file
  file="$HERDR_APP_HOME/mods/files/main.js"
  printf '%s\n' "$ANCHOR_HEADER" >> "$file"
  local before
  before=$(snapshot)
  run_install install
  assert_nonzero
  assert_out "anchor found 2 times"
  assert_out "Nothing was patched"
  assert_one_refusal
  [ "$(snapshot)" = "$before" ] || fail "expected no file to change"
  assert_missing "$(clone_dir)"
}

test_refresh_refuses_a_clone_whose_anchor_is_not_unique() {
  # A hand edit put an anchor line into the clone a second time: the refresh would not know where
  # to patch — refused with one message, before anything is written.
  new_home
  run_install install
  assert_status 0
  printf '%s\n' "$ANCHOR_HEADER" >> "$(clone_dir)/main.js"
  local before
  before=$(snapshot)
  run_install refresh
  assert_nonzero
  assert_out "anchor found 2 times"
  assert_out "would not be unique"
  assert_out "Nothing was written"
  assert_one_refusal
  [ "$(snapshot)" = "$before" ] || fail "expected no file to change"
}

test_install_refuses_when_the_stock_layout_anchor_is_missing() {
  new_home
  sed '/"mod": "files"/d' "$HERDR_APP_HOME/layouts/main.json" > "$TEST_ROOT/layout.json" \
    && mv "$TEST_ROOT/layout.json" "$HERDR_APP_HOME/layouts/main.json"
  local before
  before=$(snapshot)
  run_install install
  assert_nonzero
  assert_out "$HERDR_APP_HOME/layouts/main.json"
  assert_out "anchor not found"
  assert_one_refusal
  [ "$(snapshot)" = "$before" ] || fail "expected no file to change"
  assert_missing "$(clone_dir)"
  assert_missing "$(layout_file)"
}

test_install_refuses_a_layout_clone_whose_files_block_left_the_stock_mod() {
  new_home
  hand_clone_mod
  hand_clone_layout
  sed 's/"mod": "files"/"mod": "my-own-files"/' "$(layout_file)" > "$TEST_ROOT/layout.json" \
    && mv "$TEST_ROOT/layout.json" "$(layout_file)"
  local before
  before=$(snapshot)
  run_install install
  assert_nonzero
  assert_out "$(layout_file)"
  assert_out "Nothing was patched"
  [ "$(snapshot)" = "$before" ] || fail "expected no file to change"
}
