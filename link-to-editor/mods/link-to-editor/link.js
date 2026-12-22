// The terminal link handler of link-to-editor: what a Cmd-click (Ctrl-click) on a file path in a
// terminal does. Herdr offers the mod every path its rules claim — mod.json's one rule claims
// them all — and this module decides and performs. The decisions are logic.js's (decide() reads
// the spec's table in order), the editors' data presets.js's; this module is only the reality
// around them: it probes the clicked path (test -d / test -e — testPath's comment says why), reads
// the shared settings and the cached detection, resolves a custom command's {repo} when it is
// named, execs the chosen editor and toasts what a pass costs the click (spec #32, ticket #34).
//
// Mod hygiene: no side effects at module top level (the app's check command loads this module);
// handleLink runs only on a real click — never during `herdr-app check` — and the two once-per-
// run hints live in module state, reset when the app reloads the mod. Every asynchronous step is
// awaited inside handleLink: a handler has 30 seconds to answer (herdr.d.ts).
//
// In file order: the order-hint self-check, the launcher hint, the path answers for the clicked
// path, the {repo} of a custom command, and handleLink — the decision table's rows, in order.

import { appHome, checking, exec, layout, notify, readTextFile, shared, window } from "herdr";
import {
  COMMAND_KEY,
  DETECTED_KEY,
  EDITOR_KEY,
  LAUNCH_TIMEOUT_MS,
  MODE_KEY,
  PROBE_TIMEOUT_MS,
  clipMessage,
  decide,
  detect,
  isBinaryPath,
  launcherHint,
  namesAhead,
  orderHint,
} from "./logic.js";
import { TITLE, platformFind, urlOpenArgv } from "./presets.js";

const MOD_ID = "link-to-editor";

// This machine, spelled the way `source.machine` spells it: machines() names this computer null,
// so a local terminal's click carries machine null and anything else is another machine's.
const THIS_MACHINE = null;

// Once per app run: the order hint and the launcher hint each toast once, whatever the clicks.
let orderHintToasted = false;
let launcherHintToasted = false;

// Whether a mod declares file link rules — the only mods the order hint counts, since a URL-only
// mod ahead of this one never sees a file link. Answered from the mod's own mod.json and cached
// for the app run: nine mod.json reads are not a price a click pays twice.
const fileRulesCache = new Map();

async function hasFileRules(name) {
  if (name === MOD_ID) return true; // this mod's rule claims every path
  if (fileRulesCache.has(name)) return fileRulesCache.get(name);
  let has = false;
  try {
    const spec = JSON.parse(await readTextFile(`${appHome()}/mods/${name}/mod.json`));
    has = Array.isArray(spec?.link_handlers) && spec.link_handlers.some((rule) => rule?.kind === "file");
  } catch { /* no mod.json or an unreadable one: not a file-link mod */ }
  fileRulesCache.set(name, has);
  return has;
}

// The spec's self-check, run on every call of the handler outside a check: when the shown layout's
// link_handlers puts a file-link mod ahead of this one, the order hint is toasted — once per app
// run, the same sentence the installer prints (#35). The layout is read live; the mods' rules are
// cached above. Only the names namesAhead() puts ahead of this mod are probed — when this mod
// stands first (or is alone), no mod.json is read at all; this mod is not in the probed list, so
// orderHint's "absent mod ⇒ everything ahead" reading names exactly the file-link mods ahead of
// it and the sentence comes out the same.
async function orderSelfCheck() {
  if (orderHintToasted) return;
  const handlers = layout()?.link_handlers;
  if (!Array.isArray(handlers)) return;
  const names = handlers.filter((name) => typeof name === "string" && name !== "");
  const ahead = namesAhead(names, MOD_ID);
  if (ahead.length === 0) return;
  const isFile = await Promise.all(ahead.map(hasFileRules));
  const hint = orderHint(ahead.filter((name, i) => isFile[i]), MOD_ID);
  if (!hint) return;
  orderHintToasted = true;
  notify({ title: TITLE, body: hint, level: "warning" });
}

// The launcher hint: the file opened in the app itself, without a position — the spec shows the
// hint to install the launcher, once per app run.
function launcherHintOnce(preset) {
  if (launcherHintToasted) return;
  launcherHintToasted = true;
  notify({ title: TITLE, body: launcherHint(preset.label), level: "info" });
}

// A failure the click survives: the toast — this mod's title, the body as given, the error level —
// and "pass", so the stock opener takes the click (the branch-switch overlay's fail() pattern).
// One home for the three toast-then-pass rows of the launch-failure path.
function fail(body) {
  notify({ title: TITLE, body, level: "error" });
  return "pass";
}

// One question about a path, put to test(1): exit code 0 answers yes, a rejection or any other
// code answers no. The mod runtime's fs/promises has no stat, and its calls are gated behind
// read roots a probed path cannot carry (probed, ticket #39) — exec is ungated, so test(1) is
// the existence probe. It follows symlinks, as stat did.
async function testPath(flag, path) {
  try {
    return (await exec("test", [flag, path], { timeout: PROBE_TIMEOUT_MS })).code === 0;
  } catch { return false; }
}

// The clicked path, answered once: the two answers the decision table orders into pass rows —
// a folder, and everything else existing (a missing or unreadable path is neither; a link to a
// folder is a folder, a broken link a missing file — test follows symlinks). decide() is sync,
// so the probes happen before it runs and arrive as sync predicates.
async function pathAnswers(path) {
  if (typeof path !== "string") return { isFolder: false, exists: false };
  const isFolder = await testPath("-d", path);
  return { isFolder, exists: !isFolder && (await testPath("-e", path)) };
}

// The state decide() decides from: the shared settings, the cached detection (the last one, at
// any age — the overlay refreshes it; a click must not pay for a re-probe), whether a check runs,
// and the path answers as predicates of the clicked path.
function handlerState(link, answers) {
  return {
    mode: shared(MODE_KEY),
    machine: THIS_MACHINE,
    // Always false in practice — handleLink has already answered a check; the row is kept for the
    // awaits in between, and decide()'s checking row is pinned by tests/logic/decide.test.mjs.
    checking: checking(),
    setting: shared(EDITOR_KEY),
    found: detect(shared(DETECTED_KEY)?.probes),
    commandText: shared(COMMAND_KEY),
    exists: (p) => p === link.path && answers.exists,
    isFolder: (p) => p === link.path && answers.isFolder,
    isBinary: (p) => isBinaryPath(p),
  };
}

// The folder a path sits in — where the {repo} search starts. A root file has none.
function parentFolder(path) {
  const at = String(path ?? "").lastIndexOf("/");
  return at > 0 ? path.slice(0, at) : null;
}

// The repository a file lives in — the {repo} of the custom command, the rule (and the name)
// Power Tools'. One git call from the file's folder; null when there is none, which the grammar
// reads as "not in a repository": a standalone {repo} drops, one inside a token goes empty.
async function resolveRepo(folder) {
  if (!folder) return null;
  try {
    const r = await exec("git", ["rev-parse", "--show-toplevel"], { cwd: folder, timeout: PROBE_TIMEOUT_MS });
    return r.code === 0 ? r.stdout.trim() || null : null;
  } catch { return null; }
}

// The app itself, when only the app was found — the file still opens, and at the position when
// the preset carries a URL scheme (the VS Code family: the URL says `file/<path>:<line>[:<col>]`,
// so the missing launcher costs nothing). Without a scheme the app-only find is a bundle find,
// and on macOS an app bundle opens a file through `open -a` without a position; anywhere else the
// preset's command is the app (there an app-only find cannot happen — app and launcher are the
// same probe — except OpenIDE's, whose version print is the launcher probe). The platform is
// `window()?.platform` — the vocabulary the runtime speaks ("macos", never "darwin"); read at
// the call site, live, where a click has a window behind it.
function appOnlyArgv(editor, position, platform) {
  const url = urlOpenArgv(editor.preset, position, platform);
  if (url) return url;
  const spec = platformFind(editor.preset, platform);
  return spec.kind === "bundle" ? ["open", "-a", spec.bundle, position.path] : [spec.command, position.path];
}

/**
 * The click, decided and performed. `"pass"` hands the click on — the next mod with a matching
 * rule, else the stock opener, which is every failure's fallback; `"handled"` ends it here,
 * silent: the editor opened and the keyboard stays in the terminal.
 *
 * @param {import("herdr").LinkClick} click
 * @returns {Promise<"handled" | "pass">}
 */
export async function handleLink(click) {
  // While a check runs the handler answers "pass" without launching anything (#34) — first,
  // before the self-check and the path probes, so a click mid-check runs nothing at all.
  if (checking()) return "pass";
  // The self-check runs on every click that is not mid-check, before anything decides.
  await orderSelfCheck();

  const source = click?.source ?? {};
  // The app spells the column `link.column`; the logic spells it `col`. Nothing else changes.
  const link = click?.link?.kind === "file" ? { ...click.link, col: click.link.column } : click?.link;
  const answers = await pathAnswers(link?.path);
  const state = handlerState(link, answers);

  let result;
  try {
    result = decide({ link, source }, state);
    // A custom command's {repo} is the one thing the settings cannot know ahead of the click:
    // resolved here, only for a launch that names it, after the pass rows let the click through.
    if (result.action === "launch" && result.target.editor.custom &&
        typeof state.commandText === "string" && state.commandText.includes("{repo}")) {
      const repo = await resolveRepo(parentFolder(link.path));
      if (repo) result = decide({ link: { ...link, repo }, source }, state);
    }
  } catch (e) {
    // A broken custom command (an unknown placeholder, an unclosed quote): the launch-failure
    // row's toast, and the stock opener takes the click.
    return fail(clipMessage(e?.message));
  }

  if (result.action === "pass") return "pass";
  if (result.action === "configure") {
    // The spec's row is a text toast: the sentence points at the palette command, and the click
    // passes — the stock opener still opens the file.
    notify({ title: TITLE, body: "No editor found — open Link-to-editor: settings", level: "warning" });
    return "pass";
  }

  // launch. An argv target is exec'd as it stands — argv[0] already the launcher path detection
  // resolved inside a bundle, when it did; an appOnly target builds its argv here — the URL
  // scheme when the preset has one, the app itself otherwise — from the terminal's folder.
  const { editor } = result.target;
  const launchArgv = result.target.kind === "appOnly"
    ? appOnlyArgv(editor, { path: link.path, line: link.line, col: link.col }, window()?.platform)
    : result.target.argv;
  let r = null;
  try {
    r = await exec(launchArgv[0], launchArgv.slice(1), { cwd: source.cwd ?? undefined, timeout: LAUNCH_TIMEOUT_MS });
  } catch (e) {
    // Not even started (the launcher gone between probe and click, the machine refusing): the
    // rejection's message is what the toast has.
    return fail(clipMessage(e?.message));
  }
  if (r.code !== 0) {
    return fail(clipMessage(r.stderr || r.stdout) || `The editor exited with code ${r.code}.`);
  }
  // The launcher hint names what the click actually cost: only an app-only find without a URL
  // scheme opened the file without a line — the URL presets opened at the position, so the
  // sentence would be false there.
  if (result.target.kind === "appOnly" && editor.preset.urlScheme === undefined) {
    launcherHintOnce(editor.preset);
  }
  return "handled";
}
