# AGENTS.md

## Repo overview

Collection of plugins for Herdr desktop (https://herdr.dev). Each plugin lives in its own folder named
after the plugin's `id`, so the TUI `herdr` installs a plugin as a subdirectory of this repo:

- `files-drag/` — drag a Files panel row onto a terminal panel: Herdr prints the absolute path, quoted, without Enter.
- `branch-switch/` — the branch name in the status bar becomes clickable: a popup branch list with a filter; picking one runs `git switch`.
- `space-folder/` — the spaces sidebar's "+" and cmd-n ask which folder a new space lives in: the OS folder picker feeds the stock `space.new` command.

A plugin folder contains: `README.md`, `herdr-plugin.toml` (manifest; actions wrap `install.sh` argv-style, no shell), `install.sh` (works standalone, idempotent, with refresh and uninstall), and `tests/`.

`main` is protected: changes land only through pull requests — see `CONTRIBUTING.md`.

## Testing

Pure bash, no dependencies; the installer is tested against a `herdr-app` stub on a fake `HERDR_APP_HOME`:

```sh
bash files-drag/tests/run.sh              # from the repo root
bash branch-switch/tests/run.sh           # installer tests; [name-filter] selects by substring
bash branch-switch/tests/logic/run.sh     # branch logic, node --test, no deps, Node 22+
bash space-folder/tests/run.sh            # installer tests; [name-filter] selects by substring
bash space-folder/tests/logic/run.sh      # decision logic, node --test, no deps, Node 22+
```

Real drag behavior, popups, hotkeys and actual cloning commands are verified manually (`herdr plugin link …`) — see each plugin's README. Tests check only the script's external behavior (exit code, output, file tree, stub state), not internals.

CI (`.github/workflows/tests.yml`) runs the five suites plus ShellCheck on every push and every PR. The matrix is deliberate: the suites pin their own PATH, so `ubuntu-latest` exercises Bash 5 + GNU tools and `macos-latest` Bash 3.2 + BSD tools — both legs are required checks on `main`. ShellCheck (upstream v0.10.0, `-s bash -S warning -e SC2034`) runs on the Ubuntu leg.

## Agent skills

### Issue tracker

Issues are tracked in GitHub Issues for `ablinovsibset-spec/herdr-plugins` via the `gh` CLI. See `docs/agents/issue-tracker.md`.

### Triage labels

Default vocabulary: `needs-triage`, `needs-info`, `ready-for-agent`, `ready-for-human`, `wontfix`. See `docs/agents/triage-labels.md`.

### Domain docs

Single-context: one `GLOSSARY.md` and `docs/adr/` at the repo root. See `docs/agents/domain.md`. Use the glossary's vocabulary once it exists; don't flag its absence.
