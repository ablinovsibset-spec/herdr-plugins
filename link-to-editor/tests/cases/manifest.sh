# Tests of the TUI plugin manifest herdr-plugin.toml: a thin wrapper that only runs install.sh on demand.
# The manifest is read with bash alone (the TOML subset it uses: top-level `key = "value"` and
# `key = ["a", "b"]` lines, `[[actions]]` tables); no python3, jq or node anywhere in the tests.

# trim TEXT: TEXT without leading and trailing whitespace.
trim() { printf '%s\n' "$1" | sed -E 's/^[[:space:]]+//; s/[[:space:]]+$//'; }

# toml_string VALUE: the text of a quoted TOML string VALUE, e.g. `"install"` → install.
toml_string() { local s="$1"; s=${s#\"}; s=${s%\"}; printf '%s\n' "$s"; }

# toml_array VALUE: the string elements of a one-line TOML array VALUE, one per line, e.g. `["a", "b"]`.
toml_array() {
  local s="$1" part
  local -a parts
  s=${s#\[}; s=${s%\]}
  [ -n "$s" ] || return 0
  IFS=, read -r -a parts <<< "$s"
  for part in "${parts[@]}"; do toml_string "$(trim "$part")"; done
}

# toml_argv VALUE: the elements of a TOML array VALUE in ARGV (one element per word).
toml_argv() {
  local list
  list=$(toml_array "$1")
  ARGV=()
  [ -n "$list" ] || return 0
  IFS=$'\n' read -r -d '' -a ARGV <<< "$list" || true
}

test_manifest_is_a_thin_wrapper_running_the_install_script_on_demand_only() {
  local manifest="$PLUGIN_DIR/herdr-plugin.toml" line key value section=top
  local top_id="" top_name="" top_version="" top_min="" top_platforms="" allowed_tables='actions'
  local a_id="" a_title="" a_description="" a_command="" records="" record
  local action_ids="" count=0 prog script arg
  local -a ARGV
  assert_exists "$manifest"
  assert_exists "$PLUGIN_DIR/install.sh" # actions run it as `bash install.sh <arg>` from the plugin root

  # Read the manifest: top-level keys and the [[actions]] tables (a new table ends the previous action).
  while IFS= read -r line || [ -n "$line" ]; do
    line=$(trim "$(printf '%s\n' "$line" | sed -E 's/[[:space:]]+#.*$//')")
    case "$line" in
      '' | '#'*) continue ;;
      \[\[*\]\])
        [ -z "$a_id" ] || records="$records$a_id	$a_title	$a_description	$a_command"$'\n'
        a_id="" a_title="" a_description="" a_command=""
        section=${line#\[\[}; section=${section%\]\]}
        # shellcheck disable=SC2254  # allowed_tables is a pattern by design: | separated table names
        case "$section" in
          $allowed_tables) ;;
          *) fail "unexpected [[$section]] table in the manifest: nothing may run at TUI start, be built, add panes, events, link handlers or keybindings" ;;
        esac ;;
      *=*)
        key=$(trim "${line%%=*}"); value=$(trim "${line#*=}")
        case "$section:$key" in
          top:id) top_id=$(toml_string "$value") ;;
          top:name) top_name=$(toml_string "$value") ;;
          top:version) top_version=$(toml_string "$value") ;;
          top:min_herdr_version) top_min=$(toml_string "$value") ;;
          top:platforms) top_platforms=$(toml_array "$value" | tr '\n' ' ') ;;
          top:*) ;;                          # description and other optional keys are free
          actions:id) a_id=$(toml_string "$value") ;;
          actions:title) a_title=$(toml_string "$value") ;;
          actions:description) a_description=$(toml_string "$value") ;;
          actions:command) a_command="$value" ;;
          actions:*) ;;                      # contexts and platforms of an action are optional
        esac ;;
      *) fail "unexpected line in the manifest: $line" ;;
    esac
  done < "$manifest"
  [ -z "$a_id" ] || records="$records$a_id	$a_title	$a_description	$a_command"$'\n'

  # Required top-level keys: the plugin's id is its folder name; TUI herdr 0.9 or newer; macOS and Linux.
  [ "$top_id" = link-to-editor ] || fail "expected id = \"link-to-editor\" (the plugin's folder name), got \"$top_id\""
  [ "$top_name" = link-to-editor ] || fail "expected name = \"link-to-editor\", got \"$top_name\""
  printf '%s\n' "$top_version" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$' || fail "expected a semver version, got \"$top_version\""
  [ "$top_min" = "0.9.0" ] || fail "expected min_herdr_version = \"0.9.0\", got \"$top_min\""
  case " $top_platforms " in *" macos "*) ;; *) fail "expected macos in platforms, got: $top_platforms" ;; esac
  case " $top_platforms " in *" linux "*) ;; *) fail "expected linux in platforms, got: $top_platforms" ;; esac
  [ "$top_platforms" = "macos linux " ] || fail "expected platforms to be exactly macos and linux, got: $top_platforms"

  # Exactly the install, refresh and uninstall actions, each a `bash <script> <mode>` command.
  while IFS=$'\t' read -r a_id a_title a_description a_command; do
    [ -n "$a_id" ] || continue
    count=$((count + 1)); action_ids="$action_ids$a_id "
    [ -n "$a_title" ] || fail "action $a_id: expected a non-empty title"
    [ -n "$a_description" ] || fail "action $a_id: expected a non-empty description"
    toml_argv "$a_command"
    [ "${#ARGV[@]}" -eq 3 ] || fail "action $a_id: command must be [\"bash\", \"<script>\", \"$a_id\"], got: $a_command"
    prog="${ARGV[0]}"; script="${ARGV[1]}"; arg="${ARGV[2]}"
    [ "$prog" = bash ] || fail "action $a_id: the program must be bash, got: $prog"
    case "$script" in
      /*) fail "action $a_id: the script path must be relative to the plugin root, got: $script" ;;
    esac
    assert_exists "$PLUGIN_DIR/$script"
    [ "$arg" = "$a_id" ] || fail "action $a_id: the argument must be $a_id, got: $arg"
  done <<< "$records"
  [ "$count" -eq 3 ] && [ "$(printf '%s\n' $action_ids | LC_ALL=C sort | tr '\n' ' ')" = "install refresh uninstall " ] \
    || fail "expected exactly the install, refresh and uninstall actions, found:$action_ids"
}

test_manifest_names_the_modes_the_script_understands() {
  # The three actions are the script's three modes, spelled the way its help spells them.
  run_install --help
  assert_status 0
  assert_stdout 'Usage: install.sh [install|refresh|uninstall]'
  assert_stdout '  install    (default)'
  assert_stdout '  refresh '
  assert_stdout '  uninstall '

  # Anything else is refused with the usage line.
  run_install wrong
  assert_status 2
  run_install install extra
  assert_status 2
}
