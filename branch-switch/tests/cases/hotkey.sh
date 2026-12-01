# Tests of the hotkey binding in keys.json: written when the chord is free, never over a foreign binding,
# as the last entry of "global", with the rest of the file byte-identical.

test_install_writes_the_hotkey_when_the_chord_is_free() {
  new_home
  run_install install
  assert_status 0
  assert_keys_binding
  assert_stdout "cmd-shift-g"
}
