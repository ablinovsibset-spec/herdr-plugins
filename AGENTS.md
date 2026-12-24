# AGENTS.md

## Repo overview

Collection of plugins for Herdr desktop (https://herdr.dev). Each plugin lives in its own folder named
after the plugin's `id`, so the TUI `herdr` installs a plugin as a subdirectory of this repo:

- `files-drag/` — drag a Files panel row onto a terminal panel: Herdr prints the absolute path, quoted, without Enter.
- `branch-switch/` — the branch name in a pane header becomes clickable (Herdr desktop ≥ 0.1.20): a popup branch list of that pane's repository, with a filter and a fetch button; picking one runs `git switch`.
- `space-folder/` — the spaces sidebar's "+" and cmd-n ask which folder a new space lives in: the OS folder picker feeds the stock `space.new` command.
- `plantuml-preview/` — a Preview/Source toggle on PlantUML files in the Files panel renders the diagram in place (zoom/fit, dark-light palettes, live refresh): install downloads the pinned native PlantUML engine (no Java/Graphviz) and puts the two pinned font files Herdr's SVG renderer looks for in the Herdr home (the Linux build ships neither; where it also finds no system font, every SVG is drawn without text).
- `link-to-editor/` — Cmd-click (Ctrl-click) on a file path in a terminal panel opens the file in the person's editor at the line the path ends with (nine editor presets found on the machine, or a custom command), and a settings mode switch hands the links back to Herdr without uninstalling the plugin.

A plugin folder contains: `README.md`, `herdr-plugin.toml` (manifest; actions wrap `install.sh` argv-style, no shell), `install.sh` (works standalone, idempotent, with refresh and uninstall), and `tests/`.

The installers are long (`space-folder/install.sh` is 1,800 lines), and so are the app's files under `~/.config/herdr-app` (`herdr.d.ts`, the stock mods): find the spot with `grep -n` and read ranges, not whole files, and don't re-read a file you have just edited.

`main` is protected: changes land only through pull requests — see `CONTRIBUTING.md`.

## Testing

Pure bash, no dependencies — the plantuml-preview installer suite also uses the system's own
`shasum`, `unzip` and `zip` for its engine fixtures and `node` (Node 22+) for two cases, which run
the plugin's logic module — it carries the font records next to the engine pins — to compare the
shipped engine pins and, in a second case, the shipped font records with it; the installer is tested
against a `herdr-app` stub on a fake `HERDR_APP_HOME`:

```sh
bash files-drag/tests/run.sh              # installer tests; [name-filter] selects by substring
bash branch-switch/tests/run.sh           # installer tests; [name-filter] selects by substring
bash branch-switch/tests/logic/run.sh     # branch logic, node --test, no deps, Node 22+
bash space-folder/tests/run.sh            # installer tests; [name-filter] selects by substring
bash space-folder/tests/logic/run.sh      # decision logic, node --test, no deps, Node 22+
bash plantuml-preview/tests/run.sh        # installer tests; [name-filter] selects by substring
bash plantuml-preview/tests/logic/run.sh  # preview logic, node --test, no deps, Node 22+
bash link-to-editor/tests/run.sh          # installer tests; [name-filter] selects by substring
bash link-to-editor/tests/logic/run.sh    # link-handler logic, node --test, no deps, Node 22+
```

A full installer suite takes tens of seconds per plugin. While a case is red, run only that case — `bash <plugin>/tests/run.sh <name-filter>` works in every plugin — and run the plugin's full suite at checkpoints and before handing off. CI runs the whole matrix on every push, so a local full matrix before pushing is not required.

Real drag behavior, popups, hotkeys and actual cloning commands are verified manually (`herdr plugin link …`) — see each plugin's README. Tests check only the script's external behavior (exit code, output, file tree, stub state), not internals.

CI (`.github/workflows/tests.yml`) runs the nine suites plus ShellCheck on every push and every PR. The matrix is deliberate: the suites pin their own PATH, so `ubuntu-latest` exercises Bash 5 + GNU tools and `macos-latest` Bash 3.2 + BSD tools — both legs are required checks on `main`. ShellCheck (upstream v0.10.0, `-s bash -S warning -e SC2034`) runs on the Ubuntu leg.

## Agent skills

### Issue tracker

Issues are tracked in GitHub Issues for `ablinovsibset-spec/herdr-plugins` via the `gh` CLI. See `docs/agents/issue-tracker.md`.

### Triage labels

Default vocabulary: `needs-triage`, `needs-info`, `ready-for-agent`, `ready-for-human`, `wontfix`. See `docs/agents/triage-labels.md`.

### Exploration

Give an exploration sub-agent the questions its report must answer and cap the report at about 10k characters; full findings go to a file. Research notes gathered for a spec are published with the spec — see "Research notes" in `docs/agents/issue-tracker.md`.

### Orchestration

`.agents/skills/implement-spec/SKILL.md` is this repository's version of the `implement-spec` skill; for sessions here it overrides the personal one. Its header lists the differences from the base — re-apply them when the personal skill changes.

### Domain docs

Single-context: one `GLOSSARY.md` and `docs/adr/` at the repo root. See `docs/agents/domain.md`. Use the glossary's vocabulary once it exists; don't flag its absence.
