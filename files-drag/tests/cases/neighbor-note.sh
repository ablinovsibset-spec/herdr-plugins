# Tests of the neighbor rule (ticket #23): refresh drops a plantuml-preview block carried by the
# old clone, so refresh names the command that re-runs plantuml-preview's install. Neither
# installer ever runs the other: the note is printed, nothing is invoked.

NEIGHBOR_REINSTALL_CMD='herdr plugin install ablinovsibset-spec/herdr-plugins/plantuml-preview'
NEIGHBOR_NOTE="note: the previous clone carried a plantuml-preview block; this refresh dropped it, re-run plantuml-preview's install to restore it: $NEIGHBOR_REINSTALL_CMD"

test_refresh_of_a_clone_carrying_the_neighbor_marker_prints_the_install_note() {
  new_home
  run_install install
  assert_status 0
  # plantuml-preview shares the Files clone and has added its block to the clone's main module.
  {
    printf '// plantuml-preview: start\n'
    printf '// plantuml-preview: the Preview / Source toggle (block omitted here)\n'
    printf '// plantuml-preview: end\n'
  } >> "$HERDR_APP_HOME/mods/my-files/main.js"

  run_install refresh
  assert_status 0
  # The normal refresh output comes first, the neighbor note is printed after files-drag's own work.
  assert_stdout "refreshed: mods/my-files was re-created from the current stock Files mod and patched"
  assert_stdout "$NEIGHBOR_NOTE"

  # The re-created clone carries only the drag patch, the block is gone; the stash keeps the old one.
  assert_patched_mod
  assert_line_count "$HERDR_APP_HOME/mods/my-files/main.js" 'plantuml-preview' 0
  local stash
  stash=$(stash_path)
  assert_line_count "$stash/main.js" '// plantuml-preview: start' 1
}

test_refresh_of_a_clone_without_the_neighbor_marker_prints_nothing_extra() {
  new_home
  run_install install
  assert_status 0
  # No plantuml-preview in the clone: refresh prints its own output and nothing about the neighbor.
  run_install refresh
  assert_status 0
  assert_stdout "refreshed: mods/my-files was re-created from the current stock Files mod and patched"
  assert_no_out "plantuml-preview"
  assert_patched_mod
}
