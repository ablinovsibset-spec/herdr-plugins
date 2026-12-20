# The engine pins exist twice, by decision: the installer's bash records (what a real download is
# verified against) and the logic module's copy (pinned to the research notes on spec #18, section
# 4, by the logic suite's engine.test.mjs). Every other case swaps the bash records for fixture
# values through PLANTUML_PINS_FILE, so on its own nothing compared the shipped ones with anything.
# This case runs the installer with its own pins in force and reads them off its behavior, next to
# the logic module's records, which node prints from the real module (lib.sh:
# logic_engine_record) — neither the installer nor the module is ever read as text.
# shellcheck disable=SC2154  # LOGIC_* are the logic module's records, set by lib.sh's logic_engine_record

test_shipped_engine_pins_agree_with_the_logic_module() {
  local platform requested
  for platform in macos-arm64 linux-amd64 linux-arm64; do
    new_home
    engine_platform "$platform"
    logic_engine_record "$platform"

    # A download as long as the module's record: zero bytes, since no fixture can carry the real
    # archive's SHA-256. The size check passes silently and the hash check rejects the file, so the
    # installer's warnings are where its own expected values show. (The executable's name is not
    # observable without the real archive; engine.sh covers that lookup with fixture pins.)
    head -c "$LOGIC_BYTES" /dev/zero > "$TEST_ROOT/engine-download"
    STUB_CURL_FILE="$TEST_ROOT/engine-download" run_install install
    assert_status 0

    # Version and asset: the one release URL the stub curl recorded.
    requested=$(sed -n 's/^url=\([^ ]*\) dest=.*$/\1/p' "$HERDR_APP_HOME/.curl-log")
    [ "$requested" = "https://github.com/plantuml/plantuml/releases/download/v$LOGIC_VERSION/$LOGIC_ASSET" ] \
      || fail "$platform: expected the installer to request v$LOGIC_VERSION/$LOGIC_ASSET, the logic module's record; curl was called: $(curl_log)"

    # Byte size: a record of another size stops the installer at its size warning instead.
    if grep -qiF 'download is incomplete' "$OUT" "$ERR"; then
      fail "$platform: expected the installer's pinned byte size to be the logic module's $LOGIC_BYTES: $(grep -ihF 'download is incomplete' "$OUT" "$ERR")"
    fi

    # SHA-256: the hash check's warning carries the installer's expected value.
    grep -qiF "failed its SHA-256 check (expected $LOGIC_SHA, got " "$OUT" "$ERR" \
      || fail "$platform: expected the installer's pinned SHA-256 to be the logic module's $LOGIC_SHA: $(grep -ihF 'SHA-256 check' "$OUT" "$ERR")"

    rm -rf "${TEST_ROOT:?}/home"
  done
}
