// Pure decisions for link-to-editor, the plugin that opens a clicked file path in the person's
// editor at the line. No I/O, nothing from "herdr": every function here is a function of its
// input — the one import is the preset data (presets.js) the decisions read — so it runs
// unchanged in Herdr's QuickJS mod runtime and under `node --test` (tests/logic/*.test.mjs). The
// handler (link.js, ticket #34) and the settings overlay (main.js) perform these decisions: the
// overlay probes the machine and caches detect()'s output, the handler execs the argv decide()
// builds; the installer (#35) prints the order hint this module words.
//
// In file order: detection and the pick, the handler's decision table, the custom command
// grammar, and the handler-order hint.

import { PRESETS } from "./presets.js";

/**
 * The presets found on this machine, in the spec's preference order. The input is the probe
 * results as the detection runner (main.js, #34) produced them, in whatever order it probed:
 * one `{ id, app, launcher, launcherPath? }` per preset — whether the app (the macOS bundle, on
 * Linux the command itself) and the launcher (the command, or the launcher inside the bundle)
 * were found, and, for a bundle find whose launcher was found, the launcher path it resolved.
 * Extra fields are ignored and unknown ids are dropped. A preset is found when its launcher was
 * found, or when only its app was found and the preset can open without a position (the spec
 * opens the file without a position then); an app-only find of a preset that cannot, counts as
 * not found.
 *
 * @param {Array<{ id: string, app?: boolean, launcher?: boolean, launcherPath?: string }>} probes
 * @returns {Array<{ id: string, app: boolean, launcher: boolean, launcherPath?: string, preset: object }>}
 */
export function detect(probes) {
  const byId = new Map((Array.isArray(probes) ? probes : []).map((p) => [p.id, p]));
  const found = [];
  for (const preset of PRESETS) {
    const probed = byId.get(preset.id);
    if (!probed) continue;
    const app = probed.app === true;
    const launcher = probed.launcher === true;
    if (launcher || (app && preset.canOpenWithoutPosition)) {
      // The launcher path the probe resolved, when it found a bundle's launcher: decide() builds
      // the launch argv from it. A probe without it — a command find, a cache older than the
      // field — leaves it unset, and decide() falls back to the preset's command word.
      const launcherPath = launcher && typeof probed.launcherPath === "string"
        ? probed.launcherPath
        : undefined;
      found.push({ id: preset.id, app, launcher, launcherPath, preset });
    }
  }
  return found;
}

/**
 * The editor to use, from the `link-to-editor.editor` setting and what detection found. The
 * pinned preset wins when it is found; otherwise the first found (the preference order); when
 * nothing was found, none. `"custom"` picks the custom command whatever was found — the setting
 * says the person uses one; whether the command text is usable is decide()'s business.
 *
 * @param {string|null|undefined} setting   a preset id, "custom", or nothing pinned
 * @param {Array} found                     detect()'s output
 * @returns {object|{ custom: true }|null}  a found entry, the custom marker, or null
 */
export function pick(setting, found) {
  if (setting === "custom") return { custom: true };
  const list = Array.isArray(found) ? found : [];
  const pinned = list.find((e) => e.id === setting);
  return pinned ?? list[0] ?? null;
}

/**
 * The handler's decision for one click, row by row of the spec's table, in the table's order —
 * the first matching row answers. `click` is what handleLink gets ({ link, source }); `state` is
 * what the handler knows: the `link-to-editor.mode` setting (`"herdr"` passes before anything
 * else is looked at), this machine spelled exactly as `source.machine` spells it, whether
 * `herdr-app check` runs (`checking()` — nothing is launched then), the `link-to-editor.editor`
 * setting, detect()'s cached output, the `link-to-editor.command` text, and the path's answers
 * as predicates (folder, known binary extension, exists) — the handler's reality, decided here
 * only by order.
 *
 * `pass` hands the click on (the next mod, else the usual opener target); `configure` is the
 * spec's "no editor resolved" row — the handler toasts a pointer to the settings and passes;
 * `launch` carries one discriminated target: `{ kind: "argv", argv, editor }` — argv is what to
 * exec, built from the preset's grammar (argv[0] the launcher path detection resolved inside a
 * bundle, when it did) or the custom command through command() — or `{ kind: "appOnly", editor }`
 * — only the app was found, no launcher argv exists; the handler opens without a position (at
 * the position the preset's URL scheme carries, when it has one) and hints at the launcher once.
 * The table's launch-failure row is runtime, the handler's: an error thrown here (a broken
 * custom command, command() naming the placeholder) is that row's toast-then-pass.
 *
 * @param {{ link?: object, source?: object }} click
 * @param {{ mode?: string, machine?: *, checking?: boolean, setting?: string|null,
 *           found?: Array, commandText?: string|null, exists: (p: string) => boolean,
 *           isFolder: (p: string) => boolean, isBinary: (p: string) => boolean }} state
 * @returns {{ action: "pass"|"configure"|"launch", reason: string,
 *             target: { kind: "argv", argv: string[], editor: object } |
 *                      { kind: "appOnly", editor: object } | null }}
 */
export function decide(click, state) {
  const link = click?.link ?? {};
  const source = click?.source ?? {};
  if (state?.mode === "herdr") return { action: "pass", reason: "mode-herdr", target: null };
  if (link.kind !== "file") return { action: "pass", reason: "not-file", target: null };
  if (!link.path) return { action: "pass", reason: "no-path", target: null };
  if (source.machine !== state.machine) return { action: "pass", reason: "other-machine", target: null };
  if (state.isFolder(link.path)) return { action: "pass", reason: "is-folder", target: null };
  if (state.isBinary(link.path)) return { action: "pass", reason: "is-binary", target: null };
  if (!state.exists(link.path)) return { action: "pass", reason: "missing", target: null };
  if (state.checking) return { action: "pass", reason: "checking", target: null };

  const editor = pick(state.setting, state.found);
  if (editor === null) return { action: "configure", reason: "no-editor", target: null };
  if (editor.custom && !state.commandText?.trim()) {
    return { action: "configure", reason: "no-editor", target: null };
  }

  // A column without a line is no position (the link grammar puts a column behind a line);
  // null reads as absent, whatever the app spelled it with.
  const path = link.path;
  const line = link.line ?? undefined;
  const col = link.col ?? undefined;

  if (editor.custom) {
    return {
      action: "launch",
      reason: "editor",
      target: {
        kind: "argv",
        editor,
        argv: command(state.commandText, { link: { ...link, line, col } }),
      },
    };
  }
  if (editor.launcher) {
    // The argv the preset's grammar builds, its command word replaced by the launcher path
    // detection resolved inside the bundle when it did (the substitution the presets' field map
    // documents: same words, absolute path — the click execs the bundle's own launcher, whose
    // path may contain spaces; a command find or an older cache carries no path, and the word
    // stands). The handler execs argv[0] as it receives it.
    const [commandWord, ...rest] = editor.preset.argv({ path, line, col });
    return {
      action: "launch",
      reason: "editor",
      target: { kind: "argv", editor, argv: [editor.launcherPath ?? commandWord, ...rest] },
    };
  }
  return { action: "launch", reason: "editor", target: { kind: "appOnly", editor } };
}

// The placeholders the custom command grammar knows; anything else `{word}` is an error.
const KNOWN_PLACEHOLDERS = new Set(["path", "line", "col", "repo"]);

/**
 * The custom command split into argv, one shell-like line: single and double quotes (which may
 * sit mid-token), backslash escapes (a bare `\x` makes x literal, so `\{path\}` never expands;
 * inside double quotes only `\"` and `\\` escape), whitespace between arguments, an unclosed
 * quote is an error. A quoted but empty token stays an empty argument, as a shell keeps it.
 *
 * `{path}`, `{line}`, `{col}` and `{repo}` expand wherever they stand — bare or inside double
 * quotes, never inside single quotes — and their value is never re-split: the placeholder is one
 * argument's worth of text even when the path contains spaces. `{line}` and `{col}` are `1`
 * without a line (and `{col}` is `1` when the link has a line but no column). A token whose
 * entire bare text is `{repo}` — a standalone `{repo}` — is dropped when the file is not in a
 * repository; inside a larger token (`--repo={repo}`) it expands to an empty string there.
 * Braces that are not a placeholder shape (`awk '{print $1}'`) stay literal text.
 *
 * @param {string} text           the `link-to-editor.command` setting, one line
 * @param {{ link?: object }} click   the link supplies path, line, col and repo
 * @returns {string[]}            the argv; exec argv[0] with the rest
 * @throws {Error}                an unknown `{word}` (naming it) or an unclosed quote
 */
export function command(text, click) {
  if (typeof text !== "string") throw new TypeError("the custom command must be one line of text");
  const link = click?.link ?? {};
  const value = (name) => {
    if (name === "path") return link.path ?? "";
    if (name === "line") return String(link.line ?? 1);
    if (name === "col") return String(link.col ?? 1);
    return link.repo ?? "";
  };

  const argv = [];
  let token = "";
  let quoted = false;      // the token carries quoted text: even empty it stays an argument
  let standalone = null;   // a bare placeholder that is the whole token so far: {repo} may be dropped
  let i = 0;
  const endToken = () => {
    if (!(standalone === "repo" && !link.repo) && (token !== "" || quoted)) argv.push(token);
    token = "";
    quoted = false;
    standalone = null;
  };
  const expand = (name) => {
    if (!KNOWN_PLACEHOLDERS.has(name)) {
      throw new Error(`unknown placeholder {${name}} in the custom command (known: {path}, {line}, {col}, {repo})`);
    }
    standalone = token === "" && !quoted ? name : null;
    token += value(name);
  };
  // A "{" at i: a placeholder shape expands wherever this brace stands, any other brace is
  // literal text (awk's "{print" — review's dedup: the block was written twice, bare and inside
  // double quotes). Returns the index past what it consumed.
  const brace = (i) => {
    const m = /^\{(\w+)\}/.exec(text.slice(i));
    if (m) {
      expand(m[1]);
      return i + m[0].length;
    }
    token += text[i];
    standalone = null; // literal text: the token is no longer a bare {repo}
    return i + 1;
  };

  while (i < text.length) {
    const c = text[i];
    if (c === "'") {
      quoted = true;
      standalone = null;
      const end = text.indexOf("'", i + 1);
      if (end === -1) throw new Error("unclosed single quote in the custom command");
      token += text.slice(i + 1, end);
      i = end + 1;
    } else if (c === '"') {
      quoted = true;
      standalone = null;
      i++;
      let closed = false;
      while (i < text.length) {
        if (text[i] === "\\" && (text[i + 1] === '"' || text[i + 1] === "\\")) {
          token += text[i + 1];
          i += 2;
        } else if (text[i] === '"') {
          closed = true;
          i++;
          break;
        } else if (text[i] === "{") {
          i = brace(i);
        } else {
          token += text[i];
          i++;
        }
      }
      if (!closed) throw new Error("unclosed double quote in the custom command");
    } else if (c === "\\") {
      standalone = null;
      if (i + 1 < text.length) {
        token += text[i + 1];
        i += 2;
      } else {
        token += "\\";
        i++;
      }
    } else if (c === " " || c === "\t") {
      endToken();
      i++;
    } else if (c === "{") {
      i = brace(i);
    } else {
      token += c;
      standalone = null;
      i++;
    }
  }
  endToken();
  return argv;
}

/**
 * The mods a layout's link_handlers puts ahead of `mod` — the slice the order hint and the
 * handler's self-check share (the installer's bash mirror computes the same slice; the shared
 * fixture pins the sentence both print). When `mod` is not in the array at all — the installer's
 * case, before Herdr has added the mod to the layout — every entry counts as ahead, so the hint
 * still fires while a file-link mod shares the layout. A missing, empty or non-array input has
 * nothing ahead.
 *
 * The caller decides which entries are file-link mods at all; this function only reads positions.
 *
 * @param {string[]|null|undefined} handlers   the layout's link_handlers
 * @param {string} mod                         this mod's id ("link-to-editor")
 * @returns {string[]}                         the names ahead of it, in layout order
 */
export function namesAhead(handlers, mod) {
  if (!Array.isArray(handlers)) return [];
  const at = handlers.indexOf(mod);
  return (at === -1 ? handlers : handlers.slice(0, at)).filter((name) => name !== mod);
}

/**
 * The handler-order hint, from the shown layout's `link_handlers` — the ordered list of mods the
 * layout gives Ctrl-clicks (Cmd-clicks on macOS) to. Null when nothing sits ahead of the mod
 * (namesAhead() answers that), otherwise one sentence naming every mod ahead of it, in layout
 * order — the SAME sentence the installer prints at the end of install (#35), because both print
 * this function's return; the wording has no other home.
 *
 * @param {string[]|null|undefined} handlers   the layout's link_handlers
 * @param {string} mod                         this mod's id ("link-to-editor")
 * @returns {string|null}                      the hint sentence, or null: nothing is ahead
 */
export function orderHint(handlers, mod) {
  const ahead = namesAhead(handlers, mod);
  if (ahead.length === 0) return null;
  const names = ahead.join(", ");
  const verb = ahead.length === 1 ? "passes" : "pass";
  return `link_handlers puts ${names} ahead of ${mod} in this layout: file links reach ${names} ` +
    `first, and ${mod} sees a click only when ${names} ${verb}.`;
}

// The extensions the decision table's "known binary" row names (spec #32): what the stock opener
// already opens well and an editor must not be handed. Judged by the path's last extension, case
// without a difference. Text formats stay off the list on purpose — an editor can show them:
// svg is XML, csv and lockfiles are text, pem is text.
const BINARY_EXTENSIONS = new Set([
  // raster images and documents a viewer owns
  "png", "jpg", "jpeg", "gif", "webp", "bmp", "ico", "icns", "tif", "tiff", "heic", "pdf",
  "doc", "docx", "xls", "xlsx", "ppt", "pptx", "odt", "ods", "odp", "pages", "numbers", "key",
  "psd", "ai", "sketch",
  // archives and disk images
  "zip", "tar", "gz", "tgz", "bz2", "xz", "zst", "7z", "rar", "jar", "war", "iso", "dmg",
  "pkg", "deb", "rpm", "appimage",
  // compiled code and native modules
  "exe", "dll", "so", "dylib", "a", "lib", "o", "obj", "class", "bin", "elf", "node", "pyd",
  "wasm",
  // media
  "mp3", "mp4", "m4a", "m4v", "mkv", "avi", "mov", "webm", "wav", "flac", "ogg", "oga", "opus",
  "aac",
  // fonts and databases
  "ttf", "otf", "woff", "woff2", "eot", "db", "sqlite", "sqlite3",
]);

/**
 * Whether a path ends in a known binary extension — the decision table's row that hands the click
 * to the stock opener. The last extension decides (`archive.tar.gz` is binary); a dotfile
 * (`.env`) and a path with no extension have none to speak of; the case makes no difference.
 *
 * @param {string|null|undefined} path   the `link.path` of a file click
 * @returns {boolean}
 */
export function isBinaryPath(path) {
  const base = String(path ?? "").split("/").pop() ?? "";
  const dot = base.lastIndexOf(".");
  if (dot <= 0) return false;
  return BINARY_EXTENSIONS.has(base.slice(dot + 1).toLowerCase());
}

// The cap, in characters: whatever the editor printed, the toast stays one short line.
const MESSAGE_CAP = 300;

/**
 * What a launch-failure toast says: the editor's own words as one line. Escape sequences go
 * whole (a colored stderr would otherwise leave bracket morsels behind), every remaining control
 * character becomes a space, lines join with one space and blank ones drop, and the line is
 * capped with an ellipsis when it runs over. Nothing said comes back as nothing — the caller
 * picks its fallback.
 *
 * @param {string|null|undefined} text   stderr, stdout, or an Error's message
 * @returns {string}
 */
export function clipMessage(text) {
  const line = String(text ?? "")
    .replace(/\u001B\][^\u0007\u001B]*(?:\u0007|\u001B\\)/g, "") // OSC: title, hyperlink
    .replace(/\u001B\[[0-9;?]*[A-Za-z]/g, "")                    // CSI: colors, cursor moves
    .replace(/[\u0000-\u0009\u000B-\u001F\u007F]/g, " ")         // the rest, newline kept for the split
    .split("\n")
    .map((part) => part.trim())
    .filter(Boolean)
    .join(" ")
    .replace(/ {2,}/g, " ");
  if (line.length <= MESSAGE_CAP) return line;
  return line.slice(0, Math.max(0, MESSAGE_CAP - 1)) + "…";
}

/**
 * The launcher hint: the sentence a toast shows when the file opened in the app without a
 * position because only the app was found — the handler shows it once per app run. The label is
 * the preset's (`presets.js`), so the sentence names the editor the click actually used.
 *
 * @param {string} label   the preset's label ("OpenIDE Pro", "VS Code", …)
 * @returns {string}
 */
export function launcherHint(label) {
  return `${label} was found without its command-line launcher — the file opens without a line; ` +
    `install the launcher to open files at the line.`;
}

// The settings keys, spelled exactly as the spec fixes them (#32): the mode ("external", the
// default, or "herdr"), the pinned editor (a preset id or "custom"), the custom command text, and
// the cached detection — the overlay writes these, the link handler reads them.
export const MODE_KEY = "link-to-editor.mode";
export const EDITOR_KEY = "link-to-editor.editor";
export const COMMAND_KEY = "link-to-editor.command";
export const DETECTED_KEY = "link-to-editor.detected";

// The detection cache's shape: { at: <epoch ms>, probes: [{ id, app, launcher, launcherPath? }] }
// (the launcher path rides along for a bundle find, so decide() can build the launch argv from
// it). The overlay re-probes when the cache outlives the TTL; the handler keeps serving the last
// detection at any age — a click must not pay for a refresh.
export const DETECTION_TTL_MS = 30 * 60 * 1000;

// The exec timeouts: the launch gives the editor ten seconds (the ticket's number); probes and
// the {repo} search are five — they only answer existence.
export const LAUNCH_TIMEOUT_MS = 10000;
export const PROBE_TIMEOUT_MS = 5000;

/**
 * Whether the cached detection is still fresh: a real `{ at, probes }` cache whose age sits
 * inside the TTL. A time in the future is not fresh (no clock runs backwards); anything without
 * a numeric time or a probes array is not a cache.
 *
 * @param {{ at?: unknown, probes?: unknown }|null|undefined} cache   `shared(DETECTED_KEY)`
 * @param {number} now                                                epoch ms, the caller's clock
 * @returns {boolean}
 */
export function detectionFresh(cache, now) {
  if (!cache || typeof cache !== "object") return false;
  if (!Number.isFinite(cache.at) || !Array.isArray(cache.probes)) return false;
  const age = now - cache.at;
  return age >= 0 && age < DETECTION_TTL_MS;
}
