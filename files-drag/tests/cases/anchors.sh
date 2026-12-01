# Tests of anchor validation: the script must refuse, naming the file and the reason, before creating anything.
# The stock files in the test home are edited to simulate a Herdr update that moved the anchor.

# corrupt_stock WHICH HOW: remove the anchor line (HOW=remove) or duplicate it (HOW=twice).
corrupt_stock() {
  local file line n copy
  case "$1" in
    mod) file="$HERDR_APP_HOME/mods/files/main.js"; line="$MOD_ANCHOR" ;;
    layout) file="$HERDR_APP_HOME/layouts/main.json"; line="$LAYOUT_ANCHOR" ;;
  esac
  copy="$TEST_ROOT/corrupt.tmp"
  n=$(grep -nF -- "$line" "$file" | cut -d: -f1)
  if [ "$2" = remove ]; then
    sed "$n d" "$file" > "$copy" && mv "$copy" "$file"
  else
    sed "$n p" "$file" > "$copy" && mv "$copy" "$file"
  fi
  assert_line_count "$file" "$line" "$([ "$2" = remove ] && echo 0 || echo 2)"
}

test_install_refuses_when_the_mod_anchor_is_missing() {
  new_home
  corrupt_stock mod remove
  local before
  before=$(snapshot)
  run_install install
  assert_nonzero
  assert_out "$HERDR_APP_HOME/mods/files/main.js"
  assert_out "anchor not found"
  assert_missing "$HERDR_APP_HOME/mods/my-files"
  assert_missing "$HERDR_APP_HOME/layouts/my-layout.json"
  [ "$(snapshot)" = "$before" ] || fail "expected no file to change"
  assert_shown main
}

test_install_refuses_when_the_mod_anchor_is_not_unique() {
  new_home
  corrupt_stock mod twice
  local before
  before=$(snapshot)
  run_install install
  assert_nonzero
  assert_out "$HERDR_APP_HOME/mods/files/main.js"
  assert_out "anchor found 2 times"
  assert_missing "$HERDR_APP_HOME/mods/my-files"
  assert_missing "$HERDR_APP_HOME/layouts/my-layout.json"
  [ "$(snapshot)" = "$before" ] || fail "expected no file to change"
}

test_install_refuses_when_the_layout_anchor_is_missing() {
  new_home
  corrupt_stock layout remove
  local before
  before=$(snapshot)
  run_install install
  assert_nonzero
  assert_out "$HERDR_APP_HOME/layouts/main.json"
  assert_out "anchor not found"
  assert_missing "$HERDR_APP_HOME/mods/my-files"
  assert_missing "$HERDR_APP_HOME/layouts/my-layout.json"
  [ "$(snapshot)" = "$before" ] || fail "expected no file to change"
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
  assert_missing "$HERDR_APP_HOME/mods/my-files"
  assert_missing "$HERDR_APP_HOME/layouts/my-layout.json"
  [ "$(snapshot)" = "$before" ] || fail "expected no file to change"
}

test_install_refuses_when_the_stock_mod_already_has_the_drag_line() {
  # A Herdr update that ships drag_paths itself: the anchor is still unique, but the clone would get
  # the drag source twice. The existing verification of the computed edit refuses; the home stays as it was.
  new_home
  stock_mod_learns_to_drag
  local before
  before=$(snapshot)
  run_install install
  assert_nonzero
  assert_out "drag source is not unique"
  assert_out "nothing was written"
  [ "$(snapshot)" = "$before" ] || fail "expected no file to change"
  assert_missing "$HERDR_APP_HOME/mods/my-files"
  assert_missing "$HERDR_APP_HOME/layouts/my-layout.json"
  assert_shown main
}
