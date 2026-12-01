# Tests of the agent note in $HERDR_APP_HOME/AGENTS.local.md: appended once, existing notes never rewritten.

test_note_keeps_existing_notes_and_is_never_duplicated() {
  new_home
  printf '# My notes\n\nUse zsh everywhere.\n' > "$HERDR_APP_HOME/AGENTS.local.md"
  local original
  original=$(cat "$HERDR_APP_HOME/AGENTS.local.md")

  run_install install
  assert_status 0
  local notes
  notes=$(cat "$HERDR_APP_HOME/AGENTS.local.md")
  [ "${notes#"$original"}" != "$notes" ] || fail "expected the original notes to be kept at the top"
  assert_note_once

  run_install install
  assert_status 0
  [ "$(cat "$HERDR_APP_HOME/AGENTS.local.md")" = "$notes" ] || fail "expected a re-run not to touch the notes"
  run_install refresh
  assert_status 0
  [ "$(cat "$HERDR_APP_HOME/AGENTS.local.md")" = "$notes" ] || fail "expected refresh not to duplicate the block"
  assert_note_once
}

test_note_tells_an_agent_how_to_maintain_the_setup() {
  new_home
  run_install install
  assert_status 0
  local notes="$HERDR_APP_HOME/AGENTS.local.md"
  grep -qF 'mods/my-files' "$notes" || fail "expected the note to name the mod clone"
  grep -qF 'layouts/my-layout.json' "$notes" || fail "expected the note to name the layout clone"
  grep -qF 'drag_paths' "$notes" || fail "expected the note to say why the clones exist"
  grep -qF 'install.sh" refresh' "$notes" || fail "expected the note to name the refresh command"
  grep -qF 'files-drag.refresh' "$notes" || fail "expected the note to name the plugin action"
  grep -qF 'layout.switch' "$notes" || fail "expected the note to explain the rollback"
  grep -qF 'ctrl-alt-shift-escape' "$notes" || fail "expected the note to mention Herdr's escape hatch"
}

test_note_names_the_script_by_its_own_location() {
  # The note must give an agent a command that works from any directory: the script's absolute path,
  # found by the script itself (not the working directory, not a placeholder).
  new_home
  mkdir -p "$TEST_ROOT/somewhere/else"
  OUT="$TEST_ROOT/stdout"; ERR="$TEST_ROOT/stderr"
  (cd "$TEST_ROOT/somewhere/else" && bash "$PLUGIN_DIR/install.sh" install) >"$OUT" 2>"$ERR"
  STATUS=$?
  assert_status 0
  local notes="$HERDR_APP_HOME/AGENTS.local.md" command script
  grep -qF "bash \"$PLUGIN_DIR/install.sh\"" "$notes" || fail "expected the note to name the script as \"$PLUGIN_DIR/install.sh\""
  grep -qF "bash \"$PLUGIN_DIR/install.sh\" refresh" "$notes" || fail "expected the note to name the refresh command with the absolute path"
  assert_no_placeholder_path "$notes"
  grep -qF 'herdr plugin list' "$notes" || fail "expected the note to say where the plugin path is found after an update"
  # The path in the note is the script that ran.
  command=$(grep -oE 'bash "[^"]*install\.sh"' "$notes" | head -n 1)
  script=${command#bash \"}; script=${script%\"}
  cmp "$script" "$PLUGIN_DIR/install.sh" || fail "expected the note to point at the script that ran, got: $script"
}

# assert_no_placeholder_path FILE: the agent note carries no unresolved placeholder for the script's location.
assert_no_placeholder_path() {
  ! grep -qE '<plugin-or-repo>|@@SCRIPT_DIR@@' "$1" || fail "expected no placeholder path in $1: $(grep -E '<plugin-or-repo>|@@SCRIPT_DIR@@' "$1")"
}
