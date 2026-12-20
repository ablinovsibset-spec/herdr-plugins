# Tests of the engine download (the pinned native PlantUML build): staged outside the watched
# folders, verified by byte size and then SHA-256 before anything is unpacked, the whole archive
# unpacked into the engine folder under the Herdr home outside mods/, the executable made runnable
# and verified by its version command, the staged archive deleted. Every download failure is only
# a warning — the Files patch stays installed, no engine folder and no staged file is left, and a
# later install retries the download. The fixtures and the pins file come from lib.sh: shasum and
# unzip stay real, curl is the stub (never the network).
# shellcheck disable=SC2154  # the ENGINE_ASSET_*/ENGINE_EXEC_* names are lib.sh's pinned constants

test_install_downloads_verifies_and_unpacks_the_engine() {
  new_home
  engine_fixture_setup macos-arm64
  local stock_mod
  stock_mod=$(cksum "$HERDR_APP_HOME/mods/files/main.js")

  run_install install
  assert_status 0

  # The stub recorded the pinned release URL; the download was staged outside the watched folders.
  assert_line_count "$HERDR_APP_HOME/.curl-log" "$(engine_url "$ENGINE_ASSET_macos_arm64")" 1
  local dest
  dest=$(curl_log | sed -n 's/^url=.* dest=//p' | head -n 1)
  case "$dest" in
    "$HERDR_APP_HOME"/*) fail "expected the download staged outside the Herdr home, got: $dest" ;;
    "") fail "expected the stub curl to record a destination" ;;
  esac

  # The whole archive sits in the engine folder outside mods/, runnable and verified by its version.
  assert_exists "$(engine_dir)/$ENGINE_EXEC_macos_arm64"
  assert_exists "$(engine_dir)/libjvm.so" # the whole archive, the shared library included
  [ -x "$(engine_dir)/$ENGINE_EXEC_macos_arm64" ] || fail "expected the engine executable to be runnable"
  local version
  version="$("$(engine_dir)/$ENGINE_EXEC_macos_arm64" -version 2>&1)"
  grep -qF 'PlantUML version 1.2026.10' <<< "$version" || fail "expected the unpacked engine to report its version, got: $version"

  # No staged archive and no staging folder is left anywhere in the home.
  assert_no_staged_engine
  assert_no_out "warning"
  assert_stdout "downloaded and verified"

  # The Files patch was installed as usual.
  assert_patched_mod
  [ "$(cksum "$HERDR_APP_HOME/mods/files/main.js")" = "$stock_mod" ] || fail "expected the stock mod to be untouched"
}

test_second_install_skips_the_download_when_the_unpacked_version_matches() {
  new_home
  engine_fixture_setup macos-arm64

  run_install install
  assert_status 0
  : > "$HERDR_APP_HOME/.curl-log" # only the second run's calls count
  local before
  before=$(cksum "$(engine_dir)/$ENGINE_EXEC_macos_arm64")

  run_install install
  assert_status 0
  assert_stdout "already installed"
  assert_stdout "already unpacked in $(engine_dir), skipping the download"
  # The engine was not downloaded again and was not touched.
  [ ! -s "$HERDR_APP_HOME/.curl-log" ] || fail "expected the second install not to download, curl was called: $(curl_log)"
  [ "$(cksum "$(engine_dir)/$ENGINE_EXEC_macos_arm64")" = "$before" ] || fail "expected the unpacked engine to be left alone"
}

test_install_downloads_again_when_the_unpacked_version_differs() {
  new_home
  engine_fixture_setup macos-arm64
  # An older engine is already unpacked (a previous install pinned another version).
  mkdir -p "$(engine_dir)"
  write_engine_exec "$(engine_dir)" "$ENGINE_EXEC_macos_arm64" 1.2025.7
  local old_size
  old_size=$(wc -c < "$(engine_dir)/$ENGINE_EXEC_macos_arm64")

  run_install install
  assert_status 0
  assert_line_count "$HERDR_APP_HOME/.curl-log" "$(engine_url "$ENGINE_ASSET_macos_arm64")" 1
  local new_size
  new_size=$(wc -c < "$(engine_dir)/$ENGINE_EXEC_macos_arm64")
  [ "$new_size" != "$old_size" ] || fail "expected the old engine to be replaced by the downloaded one"
  local version
  version="$("$(engine_dir)/$ENGINE_EXEC_macos_arm64" -version 2>&1)"
  grep -qF 'PlantUML version 1.2026.10' <<< "$version" || fail "expected the replaced engine to be the pinned version, got: $version"
}

# assert_failed_download_but_installed: the install succeeded anyway — the Files patch, layout and
# note stand, the warning names the reason and the fallback, and nothing of the engine is left.
assert_failed_download_but_installed() {
  assert_status 0
  assert_patched_mod
  assert_patched_layout
  assert_note_once
  assert_out "warning"
  assert_no_engine_leftovers
  assert_nothing_stashed
  assert_no_leftover_temp_files
}

test_a_wrong_hash_is_never_unpacked() {
  new_home
  engine_fixture_setup macos-arm64
  engine_fixture_wrong_hash # same size, another byte: the SHA-256 check is what rejects it

  run_install install
  assert_failed_download_but_installed
  assert_out "SHA-256"
  assert_out "re-running install with a network retries the download"
  # A later install retries the download.
  STUB_CURL_FILE="$TEST_ROOT/engine-fixture.zip" run_install install
  assert_status 0
  assert_exists "$(engine_dir)/$ENGINE_EXEC_macos_arm64"
}

test_a_truncated_download_is_rejected_by_the_byte_size() {
  new_home
  engine_fixture_setup macos-arm64
  engine_fixture_truncated # half the bytes: the byte-size check is what rejects it

  run_install install
  assert_failed_download_but_installed
  assert_out "incomplete"
  assert_out "expected $FIXTURE_SIZE bytes"
  assert_no_out "SHA-256 check" # the size check stops it before the hash
}

test_a_download_that_produces_no_file_only_warns() {
  new_home
  engine_fixture_setup macos-arm64
  STUB_CURL_ABSENT=1 run_install install

  assert_failed_download_but_installed
  assert_out "produced no file"
}

test_a_curl_error_is_a_failed_download_not_a_failed_install() {
  new_home
  engine_fixture_setup macos-arm64
  STUB_CURL_ERROR=1 run_install install

  assert_failed_download_but_installed
  assert_out "curl exited 6"
  assert_out "Could not resolve host"
}

test_unsupported_intel_mac_warns_and_names_the_fallback() {
  new_home
  engine_fixture_setup macos-arm64 # the fixture would be valid; the platform is what rejects it
  export STUB_UNAME_S="Darwin" STUB_UNAME_M="x86_64" # Intel macOS

  run_install install
  assert_status 0
  assert_patched_mod
  assert_out "warning"
  assert_out "Intel macOS"
  assert_out "no plantuml was found on PATH"
  # Nothing was downloaded and nothing is left.
  [ ! -s "$HERDR_APP_HOME/.curl-log" ] || fail "expected no download attempt on an unsupported platform: $(curl_log)"
  assert_no_engine_leftovers
}

test_unsupported_intel_mac_reports_a_plantuml_found_on_path() {
  new_home
  engine_fixture_setup macos-arm64
  export STUB_UNAME_S="Darwin" STUB_UNAME_M="x86_64" # Intel macOS
  write_engine_exec "$TEST_ROOT/bin" "plantuml" 1.2026.10 # a plantuml is on PATH

  run_install install
  assert_status 0
  assert_out "warning"
  assert_out "Intel macOS"
  # The plantuml on PATH is reported, and it is the one the preview would use.
  assert_out "the preview will use the plantuml on PATH ($TEST_ROOT/bin/plantuml)"
  assert_no_engine_leftovers
}

test_each_supported_platform_downloads_its_own_pinned_archive() {
  local platform exec_name
  for platform in macos-arm64 linux-amd64 linux-arm64; do
    new_home
    engine_fixture_setup "$platform"
    run_install install
    assert_status 0
    case "$platform" in
      macos-arm64) exec_name=$ENGINE_EXEC_macos_arm64; assert_line_count "$HERDR_APP_HOME/.curl-log" "$(engine_url "$ENGINE_ASSET_macos_arm64")" 1 ;;
      linux-amd64) exec_name=$ENGINE_EXEC_linux_amd64; assert_line_count "$HERDR_APP_HOME/.curl-log" "$(engine_url "$ENGINE_ASSET_linux_amd64")" 1 ;;
      linux-arm64) exec_name=$ENGINE_EXEC_linux_arm64; assert_line_count "$HERDR_APP_HOME/.curl-log" "$(engine_url "$ENGINE_ASSET_linux_arm64")" 1 ;;
    esac
    assert_exists "$(engine_dir)/$exec_name"
    assert_no_out "warning"
    rm -rf "${TEST_ROOT:?}/home"
  done
}

# --- A pre-fetched archive: PLANTUML_ARCHIVE ----------------------------------------------------
# PLANTUML_ARCHIVE names an archive fetched on another machine: the offline route for the engine.
# It is verified against the pin exactly like a download (byte size, then SHA-256) before anything
# is unpacked; curl is never invoked; the user's archive file survives every run byte for byte.
# A failure behaves like a failed download — a warning, the Files patch stays, no engine folder.

test_plantuml_archive_installs_the_engine_without_a_download() {
  new_home
  engine_fixture_setup macos-arm64
  local archive="$TEST_ROOT/engine-prefetched.zip"
  engine_prefetched "$archive"
  local before
  before=$(cksum "$archive")

  PLANTUML_ARCHIVE="$archive" run_install install
  assert_status 0
  # The engine was unpacked and verified — without a single curl invocation.
  assert_exists "$(engine_dir)/$ENGINE_EXEC_macos_arm64"
  [ -x "$(engine_dir)/$ENGINE_EXEC_macos_arm64" ] || fail "expected the engine executable to be runnable"
  assert_no_staged_engine
  assert_no_out "warning"
  [ ! -s "$HERDR_APP_HOME/.curl-log" ] || fail "expected no curl call with PLANTUML_ARCHIVE set: $(curl_log)"
  # The success line names the archive it came from, and the user's file survived byte for byte.
  assert_stdout "$archive"
  assert_exists "$archive"
  [ "$(cksum "$archive")" = "$before" ] || fail "expected the archive file to be left untouched"
}

test_plantuml_archive_with_a_wrong_hash_is_never_unpacked() {
  new_home
  engine_fixture_setup macos-arm64
  engine_fixture_wrong_hash # same size, another byte: the SHA-256 check is what rejects it
  local archive="$TEST_ROOT/engine-prefetched.zip"
  engine_prefetched "$archive"
  local before
  before=$(cksum "$archive")

  PLANTUML_ARCHIVE="$archive" run_install install
  assert_failed_download_but_installed
  assert_out "SHA-256"
  assert_out "re-running install with a network retries the download" # the same fallback wording
  [ ! -s "$HERDR_APP_HOME/.curl-log" ] || fail "expected no curl call with PLANTUML_ARCHIVE set: $(curl_log)"
  assert_exists "$archive"
  [ "$(cksum "$archive")" = "$before" ] || fail "expected the archive file to be left untouched"
}

test_plantuml_archive_truncated_is_rejected_by_the_byte_size() {
  new_home
  engine_fixture_setup macos-arm64
  engine_fixture_truncated # half the bytes: the byte-size check is what rejects it
  local archive="$TEST_ROOT/engine-prefetched.zip"
  engine_prefetched "$archive"
  local before
  before=$(cksum "$archive")

  PLANTUML_ARCHIVE="$archive" run_install install
  assert_failed_download_but_installed
  assert_out "incomplete"
  assert_out "expected $FIXTURE_SIZE bytes"
  assert_no_out "SHA-256 check" # the size check stops it before the hash
  [ ! -s "$HERDR_APP_HOME/.curl-log" ] || fail "expected no curl call with PLANTUML_ARCHIVE set: $(curl_log)"
  assert_exists "$archive"
  [ "$(cksum "$archive")" = "$before" ] || fail "expected the archive file to be left untouched"
}

test_plantuml_archive_pointing_at_a_missing_file_only_warns() {
  new_home
  engine_fixture_setup macos-arm64
  local archive="$TEST_ROOT/never-fetched.zip"

  PLANTUML_ARCHIVE="$archive" run_install install
  assert_failed_download_but_installed
  assert_out "$archive" # the warning names the path that was not there
  [ ! -s "$HERDR_APP_HOME/.curl-log" ] || fail "expected no curl call with PLANTUML_ARCHIVE set: $(curl_log)"
}

test_engine_up_to_date_wins_over_plantuml_archive() {
  new_home
  engine_fixture_setup macos-arm64
  run_install install
  assert_status 0
  : > "$HERDR_APP_HOME/.curl-log" # only the second run's calls count
  local before
  before=$(cksum "$(engine_dir)/$ENGINE_EXEC_macos_arm64")
  # Even an archive that would fail its checks is not looked at: the folder already holds the pin.
  printf 'not an archive\n' > "$TEST_ROOT/engine-prefetched.zip"

  PLANTUML_ARCHIVE="$TEST_ROOT/engine-prefetched.zip" run_install install
  assert_status 0
  assert_stdout "already unpacked in $(engine_dir), skipping the download"
  assert_no_out "warning"
  [ ! -s "$HERDR_APP_HOME/.curl-log" ] || fail "expected no curl call with PLANTUML_ARCHIVE set: $(curl_log)"
  [ "$(cksum "$(engine_dir)/$ENGINE_EXEC_macos_arm64")" = "$before" ] || fail "expected the unpacked engine to be left alone"
}
