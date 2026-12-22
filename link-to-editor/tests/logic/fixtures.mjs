// Shared inputs for the logic tests. Plain data in the public shapes of presets.js and logic.js,
// so a test reads as "this click, this state" without a fixture generator hiding anything.
//
// Not named *.test.mjs on purpose: the runner's glob must not pick it up.
import { PRESETS } from "../../mods/link-to-editor/presets.js";
import { detect } from "../../mods/link-to-editor/logic.js";

/** The preset a test talks about, or fails the test up front when the id is a typo. */
export function preset(id) {
  const found = PRESETS.find((p) => p.id === id);
  if (!found) throw new Error(`no preset "${id}"`);
  return found;
}

/**
 * One probe result as the detection runner (main.js, #34) hands it in: what was found of a
 * preset on this machine, and — for a bundle find — the launcher path it resolved (the argv[0]
 * decide() builds). Defaults to both found; the caller spells the misses.
 */
export function probe(id, { app = true, launcher = true, launcherPath } = {}) {
  return { id, app, launcher, launcherPath };
}

/** detect() over the named presets, all found unless a probe spec says otherwise. */
export function detectFound(...names) {
  return detect(names.map((n) => (typeof n === "string" ? probe(n) : probe(n.id, n))));
}

/**
 * A click as handleLink gets it (herdr.d.ts: { link, source }): a local file link ending in a
 * line and column by default, clicked in a terminal on this machine (machine null, the space-
 * folder spelling of "here"). The caller spells the differences.
 */
export function click({ kind = "file", path = "/Users/me/proj/src/app.ts", line = 42, col = 7, repo = null, machine = null } = {}) {
  return {
    link: { kind, path, line, col, repo },
    source: { machine, cwd: "/Users/me/proj", terminal: "t1", pane: "p1", tab: "tab1", space: "s1" },
  };
}

/**
 * The handler's state as link.js (#34) feeds it: the settings values, the cached detection
 * (detect()'s output), whether herdr-app check is running, and this machine spelled exactly as
 * source.machine spells it (null here). The fs predicates answer from a tiny fixed world:
 * /Users/me/proj/src/app.ts exists, /Users/me/proj is a folder, *.png is a known binary.
 */
export function state({ mode = "external", machine = null, checking = false, setting = null, found = [], commandText = null } = {}) {
  return {
    mode,
    machine,
    checking,
    setting,
    found,
    commandText,
    exists: (p) => p === "/Users/me/proj/src/app.ts",
    isFolder: (p) => p === "/Users/me/proj",
    isBinary: (p) => p.endsWith(".png"),
  };
}
