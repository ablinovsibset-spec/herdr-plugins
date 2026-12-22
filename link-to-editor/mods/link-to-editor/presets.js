// The nine editor presets of link-to-editor, as data — the only place the editors' find specs
// and command lines live. Pure module: no imports, no I/O, nothing from "herdr"; every entry is
// a plain object so `node --test` pins every line (tests/logic/presets.test.mjs). The order is
// the preference order the spec fixes for detection when nothing is pinned (spec #32): OpenIDE
// Pro before OpenIDE, then the rest. The handler module (link.js, ticket #34) reads this data;
// the installer (#35) prints labels from it in the settings list.
//
// Field map, per preset:
//   id                      the settings value (`link-to-editor.editor`), stable
//   label                   the name shown in the settings overlay and READMEs
//   find.macos              macOS: the app bundle and the launcher *inside* it (a path relative
//                           to the bundle); elsewhere the launcher is the `find.other.command`
//                           name looked up on PATH (Linux; Windows is out of scope). The key is
//                           the runtime's platform value — `window()?.platform` is "macos",
//                           never "darwin" (herdr.d.ts) — and platformFind picks it.
//   argv({path,line,col})   the argv the launcher takes, per the spec's table. argv[0] is the
//                           `find.other.command` word; decide() (logic.js) replaces it with the
//                           launcher path detection resolved inside the macOS bundle when it
//                           found one (same words, absolute path), and the handler execs argv[0]
//                           as it receives it. A column travels only with a line — a column
//                           never goes alone.
//   canOpenWithoutPosition  whether the file can still be opened when only the app was found
//                           (no launcher): the spec opens it without a position then
//   urlScheme               the URL scheme that opens the file even without the launcher
//                           (VS Code family, Cursor, Windsurf); other presets have none

// The mod's one display title: the toasts (link.js) and the settings overlay (main.js) spell it
// once here, so the two cannot drift.
export const TITLE = "Link-to-editor";

/** The OpenIDE launcher grammar, shared by both editions: `--line` and `--column`, the column only when a line travels with it. */
function lineColumnLauncher(command) {
  return ({ path, line, col }) => {
    const argv = [command];
    if (line !== undefined) argv.push("--line", String(line));
    if (line !== undefined && col !== undefined) argv.push("--column", String(col));
    return [...argv, path];
  };
}

/** The VS Code grammar, shared by VS Code, Insiders, Cursor and Windsurf: `-g <path>:<line>[:<col>]`, without a position the plain path. */
function gotoLauncher(command) {
  return ({ path, line, col }) => {
    if (line === undefined) return [command, path];
    const at = col === undefined ? `${path}:${line}` : `${path}:${line}:${col}`;
    return [command, "-g", at];
  };
}

export const PRESETS = [
  {
    id: "openide-pro",
    label: "OpenIDE Pro",
    find: {
      macos: { bundle: "/Applications/OpenIDE Pro.app", launcher: "Contents/MacOS/openide" },
      other: { command: "openide-pro" },
    },
    // <launcher> --line <line> --column <col> <path> — the column only when present (spec #32).
    argv: lineColumnLauncher("openide-pro"),
    canOpenWithoutPosition: true,
  },
  {
    id: "openide",
    label: "OpenIDE",
    find: {
      macos: { bundle: "/Applications/OpenIDE.app", launcher: "Contents/MacOS/openide" },
      other: { command: "openide" },
    },
    argv: lineColumnLauncher("openide"),
    canOpenWithoutPosition: true,
  },
  {
    id: "zed",
    label: "Zed",
    find: {
      macos: { bundle: "/Applications/Zed.app", launcher: "Contents/MacOS/cli" },
      other: { command: "zed" },
    },
    // [memory] `zed --line N[:M] path` — one value token (research #30 §5); prototype confirms.
    argv: ({ path, line, col }) => {
      if (line === undefined) return ["zed", path];
      return ["zed", "--line", col === undefined ? String(line) : `${line}:${col}`, path];
    },
    canOpenWithoutPosition: true,
  },
  {
    id: "vscode",
    label: "VS Code",
    find: {
      macos: {
        bundle: "/Applications/Visual Studio Code.app",
        launcher: "Contents/Resources/app/bin/code",
      },
      other: { command: "code" },
    },
    // `code -g <path>:<line>[:<col>]`; without a position, the plain path.
    argv: gotoLauncher("code"),
    canOpenWithoutPosition: true,
    urlScheme: "vscode",
  },
  {
    id: "vscode-insiders",
    label: "VS Code Insiders",
    find: {
      macos: {
        bundle: "/Applications/Visual Studio Code - Insiders.app",
        launcher: "Contents/Resources/app/bin/code-insiders",
      },
      other: { command: "code-insiders" },
    },
    argv: gotoLauncher("code-insiders"),
    canOpenWithoutPosition: true,
    urlScheme: "vscode-insiders",
  },
  {
    id: "cursor",
    label: "Cursor",
    find: {
      macos: {
        bundle: "/Applications/Cursor.app",
        launcher: "Contents/Resources/app/bin/cursor",
      },
      other: { command: "cursor" },
    },
    argv: gotoLauncher("cursor"),
    canOpenWithoutPosition: true,
    urlScheme: "cursor",
  },
  {
    id: "windsurf",
    label: "Windsurf",
    find: {
      macos: {
        bundle: "/Applications/Windsurf.app",
        launcher: "Contents/Resources/app/bin/windsurf",
      },
      other: { command: "windsurf" },
    },
    argv: gotoLauncher("windsurf"),
    canOpenWithoutPosition: true,
    urlScheme: "windsurf",
  },
  {
    id: "sublime",
    label: "Sublime Text",
    find: {
      macos: {
        bundle: "/Applications/Sublime Text.app",
        launcher: "Contents/SharedSupport/bin/subl",
      },
      other: { command: "subl" },
    },
    // `subl <path>:<line>[:<col>]` — no flag, the location rides on the path as a suffix.
    argv: ({ path, line, col }) => {
      if (line === undefined) return ["subl", path];
      return ["subl", col === undefined ? `${path}:${line}` : `${path}:${line}:${col}`];
    },
    canOpenWithoutPosition: true,
  },
  {
    id: "idea",
    label: "JetBrains IDEA",
    find: {
      macos: { bundle: "/Applications/IntelliJ IDEA.app", launcher: "Contents/MacOS/idea" },
      other: { command: "idea" },
    },
    // [memory] `idea --line <line> <path>` (spec #32; research #30 §5 saw an optional --column
    // that the spec dropped) — the column is not sent; the prototype may restore it.
    argv: ({ path, line }) => (line === undefined ? ["idea", path] : ["idea", "--line", String(line), path]),
    canOpenWithoutPosition: true,
  },
];

/**
 * The find spec a preset uses on a platform: the macOS bundle with the launcher path joined onto
 * it, or the command name looked up on PATH anywhere else. `platform` is a `window()?.platform`
 * value ("linux" | "macos" | "windows" — the vocabulary the runtime speaks, herdr.d.ts; null
 * while `herdr-app check` runs, when nothing probes); every non-`"macos"` platform reads
 * `find.other`. The join is resolved once, here, so the probe runner (main.js, ticket #34)
 * answers exactly one question per path it probes.
 *
 * @param {object} preset    one of PRESETS
 * @param {string|null} platform  a window()?.platform value ("macos", "linux", "windows")
 * @returns {{ kind: "bundle", bundle: string, launcherPath: string } |
 *           { kind: "command", command: string }}
 */
export function platformFind(preset, platform) {
  const spec = preset.find[platform] ?? preset.find.other;
  if (spec.command !== undefined) return { kind: "command", command: spec.command };
  return {
    kind: "bundle",
    bundle: spec.bundle,
    launcherPath: `${spec.bundle}/${spec.launcher}`,
  };
}

/**
 * The argv that opens the file through a preset's URL scheme — the spec's app-only fallback for
 * the four presets that carry one (VS Code, VS Code Insiders, Cursor, Windsurf): when only the
 * app was found and the launcher was not, the URL carries the position the missing launcher would
 * have, `<scheme>://file/<path>[:<line>[:<col>]]`, opened with `open` on macOS and `xdg-open`
 * anywhere else. The column travels only with a line, as in every argv; a null position reads as
 * an absent one. Presets without a urlScheme have no URL — null; the caller opens the app itself
 * instead (`open -a` / the command), without a position.
 *
 * @param {object} preset    one of PRESETS
 * @param {{ path: string, line?: number|null, col?: number|null }} position   the click's position
 * @param {string|null} platform  a window()?.platform value ("macos", "linux", "windows")
 * @returns {string[]|null}  `[open|xdg-open, url]`, or null when the preset has no urlScheme
 */
export function urlOpenArgv(preset, position, platform) {
  if (preset.urlScheme === undefined) return null;
  const line = position.line ?? undefined;
  const col = position.col ?? undefined;
  // The path is absolute; its leading slash is the one `file/` already carries.
  const at = String(position.path).replace(/^\//, "");
  let url = `${preset.urlScheme}://file/${at}`;
  if (line !== undefined) url += col === undefined ? `:${line}` : `:${line}:${col}`;
  return [platform === "macos" ? "open" : "xdg-open", url];
}
