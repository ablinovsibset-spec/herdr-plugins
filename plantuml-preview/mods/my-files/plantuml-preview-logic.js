// The decisions of plantuml-preview, pure and shared: no imports, no I/O, nothing from the app —
// the only place where the plugin's behavior is decided, so `node --test` can pin every rule
// (plantuml-preview/tests/logic/). The Files hook's marked block and the glue module
// (plantuml-preview.js, next to this file) consult these functions; neither changes a decision here.
//
// Filled in over several plugin versions: the extension decision, the engine decisions (this
// version's engine download and lookup, ticket #20), the zoom, palette and error decisions later.

// --- The engine download (pinned; research notes on spec #18, section 4) ------------------------

// The PlantUML release the installer downloads. The asset names, byte sizes and SHA-256 values are
// pinned: GitHub Releases downloads can arrive truncated, so a mismatch is a failed download, never
// a corrupt release. Upstream publishes no checksum files — the hashes were computed from the
// release archives once (research notes §4).
export const ENGINE_VERSION = "1.2026.10";

// One pinned record per supported platform. `executable` is the name of the engine file inside the
// archive (the macOS archive holds exactly that one file; the Linux archives are the executable
// plus the runtime's shared libraries, all unpacked whole).
const ENGINE_ARCHIVES = {
  "macos-arm64": {
    supported: true,
    asset: "native-plantuml-macos-arm64-1.2026.10.zip",
    bytes: 53860643,
    sha256: "2048ee3fcaa99e43db4ff5e242b06ee9c0346c047f4649eec61fcf6f68b72372",
    executable: "plantuml",
  },
  "linux-amd64": {
    supported: true,
    asset: "native-plantuml-linux-amd64-1.2026.10.zip",
    bytes: 51097266,
    sha256: "ff48ceb0e2c01d80fa96f09d44c84c00f9b8625f711ccc64cd34de57742ba801",
    executable: "plantuml",
  },
  "linux-arm64": {
    supported: true,
    asset: "native-plantuml-linux-arm64-1.2026.10.zip",
    bytes: 49547067,
    sha256: "ea47dd16801b249cf27a641acae507eae9398fcaa1794d94095f2da2c7ffc48a",
    executable: "plantuml",
  },
};

// enginePlatform(PLATFORM): the pinned download for a platform id ("macos-arm64", "linux-amd64",
// "linux-arm64" — the ids the installer's uname case computes), or supported: false with the reason.
// Intel macOS has no native build at all; Windows' archive is pinned upstream for completeness but
// is out of scope here. Reads nothing else.
export function enginePlatform(platform) {
  const archive = ENGINE_ARCHIVES[platform];
  if (archive) return archive;
  const reasons = {
    "macos-x64": "no native PlantUML build for Intel macOS",
    "windows-x64": "Windows is not supported by this plugin",
  };
  return { supported: false, reason: reasons[platform] ?? "no native PlantUML build for this platform" };
}

// --- The engine lookup at render time -----------------------------------------------------------

// engineLookup(UNPACKED, PATH_FOUND): what a render runs, in this order — the unpacked engine from
// the engine folder (an absolute path), then a `plantuml` on PATH (always run by that name, never
// by a resolved path), otherwise a message saying what to run. The inputs are the glue's findings:
// null/"" when absent — PATH_FOUND only says the name exists on PATH, its value is never a command.
// The command is always an argument list (here: the engine alone; engineArgs appends the file).
export function engineLookup(unpacked, pathFound) {
  if (unpacked) return { kind: "unpacked", command: [unpacked] };
  if (pathFound) return { kind: "path", command: ["plantuml"] };
  return {
    kind: "missing",
    message:
      "No PlantUML engine is available for the preview. " +
      "Re-run the plugin's install to download it, or install a plantuml command on PATH.",
  };
}

// --- The engine call ----------------------------------------------------------------------------

// A render stops after this long (the runaway-diagram guard; the app's exec applies it).
export const RENDER_TIMEOUT_MS = 10000;

// The neutral dark parameter set (research notes §4): light text and arrows on dark fills, so a
// diagram reads as part of a dark panel. Command-line -S parameters are defaults: a diagram that
// sets its own skinparams or theme still wins.
const DARK_PARAMETERS = [
  "-SdefaultFontColor=#DDDDDD",
  "-SarrowColor=#AAAAAA",
  "-SarrowFontColor=#DDDDDD",
  "-SparticipantBackgroundColor=#2A2A2A",
  "-SparticipantBorderColor=#AAAAAA",
  "-SdatabaseBackgroundColor=#2A2A2A",
  "-SdatabaseBorderColor=#AAAAAA",
  "-SnoteBackgroundColor=#333333",
  "-SnoteBorderColor=#888888",
  "-SsequenceLifeLineBorderColor=#666666",
];

// engineArgs({ file, outDir, dark }): the engine call for one render — always an argument list,
// never a shell string, never stdin (the app's exec takes argv only). SVG output, the built-in
// Smetana layout (Graphviz is never needed), no metadata, and a transparent background in both
// palettes so no white or black slab sits on the panel. dark: true adds the neutral dark parameter
// set; dark: false keeps PlantUML's own colors. The output folder is the render folder (an absolute
// path is used as is), the file path is the last argument, and the working directory is the file's
// folder, so relative !include paths resolve next to it.
export function engineArgs({ file, outDir, dark }) {
  const argv = ["-tsvg", "-Playout=smetana", "-nometadata", "-SbackgroundColor=transparent"];
  if (dark) argv.push(...DARK_PARAMETERS);
  argv.push("-o", outDir, file);
  const slash = file.lastIndexOf("/");
  const backslash = file.lastIndexOf("\\");
  const cwd = file.slice(0, Math.max(slash, backslash));
  return { argv, cwd, timeoutMs: RENDER_TIMEOUT_MS };
}

// --- The render folders -------------------------------------------------------------------------
// Every render writes into its own folder inside the hidden root (<appHome>/.plantuml-preview, set
// up by the glue): Herdr reloads a mod whenever a file in it is saved and loads images only from its
// home, so the renders live outside mods/ and nothing is ever written into the project.

// A render folder older than this is swept at a copy's first render. The ten minutes keep one copy
// from deleting a sibling copy's fresh render (the previous folder of the SAME copy is deleted
// separately, once the new picture is shown).
export const RENDER_TTL_MS = 10 * 60 * 1000;

// renderFolderName(NOW): the per-render folder's name — the creation time in UTC, `:` and `.` folded
// to `-` so the name is glob- and shell-safe, sortable as a plain string, and parsable back by
// renderFolderAgeMs. Example: 2026-12-18T09-30-00-123Z.
export function renderFolderName(now) {
  return new Date(now).toISOString().replace(/[:.]/g, "-");
}

// renderFolderAgeMs(NAME, NOW): the elapsed time the NAME's leading creation time implies, or null
// when the name is not a render-folder name — the sweep deletes only what it understands.
export function renderFolderAgeMs(name, now) {
  const m = /^(\d{4})-(\d{2})-(\d{2})T(\d{2})-(\d{2})-(\d{2})-(\d{3})Z$/.exec(name);
  if (!m) return null;
  const created = Date.UTC(Number(m[1]), Number(m[2]) - 1, Number(m[3]), Number(m[4]), Number(m[5]), Number(m[6]), Number(m[7]));
  if (!Number.isFinite(created)) return null;
  return Math.max(0, now - created);
}

// isStaleRenderFolder(NAME, NOW): true when NAME is a render-folder name older than the ten-minute
// TTL. A name that is not a render folder is never stale (never swept).
export function isStaleRenderFolder(name, now) {
  const age = renderFolderAgeMs(name, now);
  return age !== null && age > RENDER_TTL_MS;
}

// --- The diagrams of one render ------------------------------------------------------------------

// diagramOrder(NAMES): the SVG files a render produced, in the order they are shown. The engine
// names them <base>.svg (the first diagram) and <base>_001.svg, <base>_002.svg, … in document
// order; the suffixes are shown by VALUE, not alphabetically (9 before 10). The unsuffixed file
// comes first; names that are not diagram files of that shape go last, alphabetical.
export function diagramOrder(names) {
  const keyed = names.map((name) => {
    const m = /^(.*?)(?:_(\d+))?\.svg$/i.exec(name);
    if (!m) return { name, diagram: false, suffix: -1 };
    return { name, diagram: true, suffix: m[2] === undefined ? -1 : Number(m[2]) };
  });
  return keyed.sort((a, b) => {
    if (a.diagram !== b.diagram) return a.diagram ? -1 : 1;
    if (a.suffix !== b.suffix) return a.suffix - b.suffix;
    return a.name.localeCompare(b.name);
  }).map((k) => k.name);
}

// --- The natural size of an SVG -----------------------------------------------------------------

// svgNaturalSize(TEXT): the picture's natural size from its SVG header — the width/height
// attributes of the opening <svg …> tag (a `px` or `pt` unit is ignored), falling back to the
// viewBox dimensions, or null when the header states neither (the glue leaves the image unsized,
// which draws it at its natural pixel size).
export function svgNaturalSize(text) {
  if (typeof text !== "string") return null;
  const tag = /<svg\b[^>]*>/i.exec(text);
  if (!tag) return null;
  const head = tag[0];
  const dim = (attr) => {
    const m = new RegExp(`\\b${attr}\\s*=\\s*"\\s*([\\d.]+)\\s*(?:px|pt)?\\s*"`, "i").exec(head);
    return m ? Number(m[1]) : null;
  };
  const width = dim("width");
  const height = dim("height");
  if (width !== null && height !== null) return { width, height };
  const box = /\bviewBox\s*=\s*"\s*[-\d.]+[\s,]+[-\d.]+[\s,]+([\d.]+)[\s,]+([\d.]+)\s*"/i.exec(head);
  if (box) return { width: Number(box[1]), height: Number(box[2]) };
  return null;
}

// --- The engine's error message -----------------------------------------------------------------

// The longest message shown for a failed render (research notes: control characters out, length
// capped). The cap applies to the whole message, whatever produced it.
export const RENDER_ERROR_MAX_CHARS = 300;

// The message for a render the app's exec stopped at the timeout (the runaway-diagram guard,
// RENDER_TIMEOUT_MS).
export const RENDER_TIMEOUT_MESSAGE =
  "The diagram took longer than 10 seconds to render and was stopped.";

// cleanErrorText(TEXT): the engine's wording with control characters (line breaks included) folded
// to single spaces, and trimmed — shown to the user as a single line.
function cleanErrorText(text) {
  return String(text).replace(/[\x00-\x1f\x7f]+/g, " ").replace(/\s+/g, " ").trim();
}

// renderErrorMessage(EXIT_CODE, STDERR): what the panel shows when the engine exited non-zero.
// PlantUML reports a syntax error as exit 200 with `ERROR <n> <message>` and `Error line N in
// standard input` on stderr: the line number and the message are both kept, control characters are
// stripped, and the whole message is capped. Anything else names the exit code and carries stderr.
export function renderErrorMessage(exitCode, stderr) {
  const text = cleanErrorText(stderr ?? "");
  const line = /\berror line (\d+)\b/i.exec(text);
  const message = /\bERROR\s+\d+\s+(.*?)\s*(?:\bError line \d+\b.*)?$/i.exec(text);
  let body;
  if (line && message) {
    body = `PlantUML error on line ${line[1]}: ${message[1]}`;
  } else if (message) {
    body = `PlantUML error: ${message[1]}`;
  } else if (text) {
    body = `PlantUML exited with code ${exitCode}: ${text}`;
  } else {
    body = `PlantUML exited with code ${exitCode}`;
  }
  return body.length > RENDER_ERROR_MAX_CHARS ? `${body.slice(0, RENDER_ERROR_MAX_CHARS)}…` : body;
}

// The PlantUML extensions the preview recognizes, with the dot, lower case.
export const PLANTUML_EXTENSIONS = [".puml", ".plantuml", ".pu", ".iuml", ".wsd"];

const PLANTUML_EXTENSION_SET = new Set(PLANTUML_EXTENSIONS);

// isPlantUmlFile(NAME): true when NAME is a PlantUML file — the text after the last dot of its last
// path segment ("/" or "\" separate) is one of the five extensions, whatever the letter case. A name
// without a dot, a hidden dotfile (no name before the dot), and anything that is not a string is
// never a PlantUML file. Reads NAME, never changes it.
export function isPlantUmlFile(name) {
  if (typeof name !== "string") return false;
  const base = name.split(/[\\/]/).pop();
  const dot = base.lastIndexOf(".");
  if (dot <= 0) return false; // no dot, or the dotfile's leading dot
  return PLANTUML_EXTENSION_SET.has(base.slice(dot).toLowerCase());
}
