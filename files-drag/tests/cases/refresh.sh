# Tests of `install.sh refresh`: re-create the mod clone from the current stock mod, keep the layout clone.

test_refresh_recreates_the_mod_clone_and_keeps_the_layout() {
  new_home
  run_install install
  assert_status 0
  # A Herdr update shipped a new stock Files mod (and bumped the recorded version), the user edited the layout clone by hand.
  printf '\n// added by a Herdr update\n' >> "$HERDR_APP_HOME/mods/files/main.js"
  printf '// my manual layout edit\n' >> "$HERDR_APP_HOME/layouts/my-layout.json"
  local layout_before
  layout_before=$(cksum "$HERDR_APP_HOME/layouts/my-layout.json")
  local stock_before
  stock_before=$(cksum "$HERDR_APP_HOME/mods/files/main.js")

  STUB_HERDR_VERSION=0.1.19 run_install refresh
  assert_status 0
  assert_patched_mod
  assert_line_count "$HERDR_APP_HOME/mods/my-files/main.js" 'added by a Herdr update' 1
  grep -qF '"version": "0.1.19"' "$HERDR_APP_HOME/mods/my-files/mod.json" || fail "expected the new clone to record the current version"

  local stash
  stash=$(stash_path)
  case "$stash" in
    *"/mods-old/my-files.old-"*) ;;
    *) fail "expected the stash under mods-old/my-files.old-<time>, got $stash" ;;
  esac
  assert_exists "$stash/main.js"
  assert_line_count "$stash/main.js" 'added by a Herdr update' 0 # the previous clone, from the previous stock
  assert_line_count "$stash/main.js" '.drag_paths(' 1          # which was the working, patched clone
  ! ls -d "$HERDR_APP_HOME"/mods/my-files.old-* 2>/dev/null || fail "expected the old clone to be moved out of mods/"

  [ "$(cksum "$HERDR_APP_HOME/layouts/my-layout.json")" = "$layout_before" ] || fail "expected the layout clone to be byte-identical"
  [ "$(cksum "$HERDR_APP_HOME/mods/files/main.js")" = "$stock_before" ] || fail "expected the stock mod to be untouched"
  assert_stdout "check passed"
  assert_stdout '"errors": []'
  assert_shown my-layout
}
