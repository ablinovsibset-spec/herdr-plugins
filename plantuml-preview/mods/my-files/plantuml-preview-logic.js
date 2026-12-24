// The decisions of plantuml-preview, pure and shared: no imports, no I/O, nothing from the app —
// the only place where the plugin's behavior is decided, so `node --test` can pin every rule
// (plantuml-preview/tests/logic/). The Files hook's marked block and the glue module
// (plantuml-preview.js, next to this file) consult these functions; neither changes a decision here.
//
// In file order: the engine download (the pinned records) and the lookup at render time, the
// engine call and its palette, the zoom ladder and fit (the factor a click steps from included),
// the rescaled copies a zoom past 100 % shows (the file a diagram is shown from, which copies are
// still missing, what a render does once it ensured them and what a click does once it wrote
// them), the live-refresh timings, the render folders, the order and the natural size of the
// diagrams, the engine's error message, and the file extension.

// --- The engine download (pinned; research notes on spec #18, section 4) ------------------------

// The PlantUML release the installer downloads. The asset names, byte sizes and SHA-256 values are
// pinned: GitHub Releases downloads can arrive truncated, so a mismatch is a failed download, never
// a corrupt release. Upstream publishes no checksum files — the hashes were computed from the
// release archives once (research notes §4). install.sh carries the same records in bash and
// verifies the download against them; the installer suite's tests/cases/pins.sh fails when the two
// copies differ.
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

// --- The zoom ladder -----------------------------------------------------------------------------

// The ladder the −/+ buttons walk, smallest first. Fit is not on the ladder: it is whatever
// factor (≤ 100 %) makes the widest diagram fit the panel, and the buttons walk from it too.
export const ZOOM_LADDER = [0.25, 0.5, 0.75, 1, 1.25, 1.5, 2, 3, 4];

// The smallest factor the preview ever shows a diagram at — the ladder's smallest step. A panel
// too narrow for even that (padding alone wider than the panel) clamps here.
export const ZOOM_MIN = ZOOM_LADDER[0];

// The padding around the picture area, both sides together. The glue pads the preview's boxes with
// half of it (`.p(PREVIEW_PADDING_PX / 2)`) and Fit fits a diagram into the panel width minus all
// of it — one number for both, so they cannot drift apart.
export const PREVIEW_PADDING_PX = 24;

// Factors this close to a ladder step count as at the step: a fit factor can land a float hair
// beside a step (available/natural rarely divides exactly), and that is "at" it, not "between".
const ZOOM_STEP_EPSILON = 1e-9;

// zoomStep(FACTOR, DIRECTION): the next ladder step above (+1) or below (−1) the FACTOR, clamped
// at the ends (+ from 4 stays at 4, − from 0.25 stays at 0.25). At a step (a hair beside one
// counts) the strictly next step is taken; between steps the nearest step beyond the factor is.
// A factor that is not a finite number is read as 100 %.
export function zoomStep(factor, direction) {
  if (!Number.isFinite(factor)) factor = 1;
  const at = ZOOM_LADDER.findIndex(step => Math.abs(step - factor) <= ZOOM_STEP_EPSILON);
  if (at !== -1) {
    const next = at + (direction > 0 ? 1 : -1);
    return ZOOM_LADDER[Math.min(ZOOM_LADDER.length - 1, Math.max(0, next))];
  }
  if (direction > 0) {
    for (const step of ZOOM_LADDER) if (step > factor) return step;
    return ZOOM_LADDER[ZOOM_LADDER.length - 1];
  }
  for (let i = ZOOM_LADDER.length - 1; i >= 0; i--) if (ZOOM_LADDER[i] < factor) return ZOOM_LADDER[i];
  return ZOOM_LADDER[0];
}

// stepOrigin(IN_FORCE, TARGET): the factor a click's ladder step starts from. TARGET is the factor
// the latest click asked for while its copies are still being written (the glue's zoomTarget; null
// when no click is unanswered): the next click steps from there, not from IN_FORCE — the factor in
// force has not moved yet, and from it `+,+` would be one step and `+,−` one step down. Each new
// click makes the target its own; a click that moves at once, Fit, and the landing or the giving-up
// of the write clear it. So a step starts from IN_FORCE — a chosen step, or the fit factor —
// whenever nothing is unanswered.
export function stepOrigin(inForce, target) {
  return target ?? inForce;
}

// fitFactor(NATURAL_WIDTH, PANEL_WIDTH): the factor Fit shows a diagram of that natural width at —
// the largest factor up to 100 % at which it fits the panel width minus the padding. A diagram
// narrower than the panel fits at exactly 100 % (small diagrams are never blown up); the factor
// is not quantized to the ladder, but a panel too narrow for even ZOOM_MIN clamps there.
// Degenerate inputs (nothing known to fit, no room to fit in) read as 100 %.
export function fitFactor(naturalWidth, panelWidth) {
  if (!Number.isFinite(naturalWidth) || naturalWidth <= 0) return 1;
  if (!Number.isFinite(panelWidth) || panelWidth <= 0) return 1;
  const available = panelWidth - PREVIEW_PADDING_PX;
  if (available <= 0) return ZOOM_MIN;
  const fit = available / naturalWidth;
  if (fit >= 1) return 1;
  return Math.max(ZOOM_MIN, fit);
}

// widestDiagramWidth(SIZES): the widest natural width among the file's diagrams — Fit scales every
// diagram of the file by one factor, so the widest one decides it. Diagrams whose natural size the
// SVG header did not state have nothing to fit and are skipped; when no diagram's size is known
// the fit cannot be computed and null comes back (the glue shows such diagrams unsized).
export function widestDiagramWidth(sizes) {
  let widest = null;
  for (const size of Array.isArray(sizes) ? sizes : []) {
    const width = size?.width;
    if (Number.isFinite(width) && width > 0 && (widest === null || width > widest)) widest = width;
  }
  return widest;
}

// scaledSize(SIZE, FACTOR): the element size a diagram of that natural size is shown at — both
// dimensions scaled by the factor, so the aspect ratio is kept exactly (a sized image scales the
// whole picture). A diagram without a known natural size, or a factor that is not a positive
// finite number, scales nothing: null, and the glue leaves the image unsized.
export function scaledSize(size, factor) {
  if (!size) return null;
  if (!Number.isFinite(size.width) || !Number.isFinite(size.height)) return null;
  if (!Number.isFinite(factor) || factor <= 0) return null;
  return { width: size.width * factor, height: size.height * factor };
}

// --- The rescaled copies ------------------------------------------------------------------------

// zoomCopyName(NAME, FACTOR): the render-folder file name of a diagram's rescaled copy at FACTOR —
// `<base>@<pct>.svg`, the factor in whole percents (`t.svg` → `t@125.svg`, `t_001.svg` →
// `t_001@125.svg`). The copies sit beside the originals in the per-render folder and go with it
// when it is swept or dropped; the `@` cannot collide with the engine's own `<base>_NNN.svg`
// names. A NAME that is not an `.svg` name, or a FACTOR that is not a positive finite number,
// has no copy: null.
export function zoomCopyName(name, factor) {
  if (typeof name !== "string" || !/\.svg$/i.test(name)) return null;
  if (!Number.isFinite(factor) || factor <= 0) return null;
  return `${name.slice(0, name.length - 4)}@${Math.round(factor * 100)}.svg`;
}

// svgTag(TEXT): the opening <svg …> tag of an SVG text — the pattern match (`[0]` is the tag's
// text, `.index` where it starts) — or null when there is none. The two readers of an SVG header
// find the tag through this one pattern, so they agree on what the opening tag is: rescaledSvg,
// which restates it, and svgNaturalSize, which reads it.
function svgTag(text) {
  return /<svg\b[^>]*>/i.exec(text);
}

// sizeAttributePattern(ATTR): the pattern of a size attribute as the opening <svg> tag states it —
// `width="118px"`, `height="131"`; the unit (px or pt) is optional and whitespace may sit inside
// the quotes — with the parts captured apart, in this order: the attribute up to its opening
// quote, the number, the unit, the closing quote. The two readers of a header's stated size share
// it, so they agree on what a stated size is; the viewBox is svgNaturalSize's fallback alone — a
// copy can only multiply a size the header states.
function sizeAttributePattern(attr) {
  return new RegExp(`(\\b${attr}\\s*=\\s*")\\s*([\\d.]+)\\s*(px|pt)?\\s*(")`, "i");
}

// rescaledSvg(TEXT, FACTOR): the text of an SVG restated at FACTOR — the opening <svg> tag's
// stated size multiplied by the factor, in BOTH places a header states it: the width/height
// attributes and the style rule (a CSS width wins over the presentation attribute, so one
// without the other would leave the picture unscaled). The viewBox and every other byte are
// untouched: the geometry stays, only the stated box grows. Why copies exist at all: the app's
// image element never draws an SVG above its stated size, so a zoom past 100 % is shown from a
// copy whose stated size is the target, not from the original. A header that states no size
// (viewBox only, or half of the pair), a text without an <svg> tag, or a FACTOR that is not a
// positive finite number restates nothing: null, and the caller keeps the original file.
export function rescaledSvg(text, factor) {
  if (typeof text !== "string") return null;
  if (!Number.isFinite(factor) || factor <= 0) return null;
  const tag = svgTag(text);
  if (!tag) return null;
  let head = tag[0];
  const found = new Set(); // the dimensions the header states: "width", "height"
  // A restated number keeps 1/1000 px of precision: float noise (118 × 1.1) never reaches the file.
  const roundedToThousandth = (n) => String(Math.round(n * 1000) / 1000);
  // scale(VALUE, UNIT): one stated size — the header's VALUE, as text, times the factor, in its
  // unit. Nothing else: which dimension it restated is the caller's to note.
  const scale = (value, unit) => `${roundedToThousandth(Number(value) * factor)}${unit ?? ""}`;
  // The style rule's values and the header's two attributes: each restated in its own place, and
  // each noting the dimension it restated.
  const scaleStyleValue = (rule) => rule.replace(/\b(width|height)\s*:\s*([\d.]+)\s*(px|pt)?/gi,
    (all, name, value, unit) => {
      found.add(name.toLowerCase());
      return `${name}:${scale(value, unit)}`;
    });
  const scaleAttribute = (name) => {
    head = head.replace(sizeAttributePattern(name),
      (all, pre, value, unit, post) => {
        found.add(name);
        return `${pre}${scale(value, unit)}${post}`;
      });
  };
  const style = /\bstyle\s*=\s*"([^"]*)"/i.exec(head);
  if (style) head = head.slice(0, style.index) + `style="${scaleStyleValue(style[1])}"` + head.slice(style.index + style[0].length);
  scaleAttribute("width");
  scaleAttribute("height");
  if (!found.has("width") || !found.has("height")) return null;
  return text.slice(0, tag.index) + head + text.slice(tag.index + tag[0].length);
}

// past100(FACTOR): whether the zoom at FACTOR is past 100 % — the only zoom that has copies at all.
// At or below 100 % the original file downscales into the box; 100 % itself is not past it. The
// one place the threshold is decided: shownCopy, shownPicture and — through them — copiesNeeded
// read it, and the glue guards nothing.
function past100(factor) {
  return factor > 1;
}

// shownCopy(DIAGRAM, FACTOR, RECORD): the copy a zoom at FACTOR shows a diagram from, or null when
// the diagram is never shown from one — at or below 100 % (past100: nothing is written there);
// without a known size (nothing for scaledSize to size); when the record marks it unscalable (its
// header could not be restated); when its name gives no copy (zoomCopyName → null: there is no file
// to show it from). The one rule copiesNeeded and shownPicture share: what is shown from a copy is
// what needs a copy.
function shownCopy(diagram, factor, record) {
  if (!past100(factor)) return null;
  if (scaledSize(diagram, factor) === null) return null;
  if (record.unscalable.has(diagram.name)) return null;
  return zoomCopyName(diagram.name, factor);
}

// copiesNeeded(DIAGRAMS, FACTOR, RECORD): the rescaled copies of DIAGRAMS still missing at FACTOR,
// in DIAGRAMS' order — for each `{ name, copy }`: the diagram's file in the folder (the source the
// glue reads) and the copy's name (the file it writes). An empty answer: the factor moves without
// a write. RECORD is one folder's record, `{ written, unscalable }` — two Sets, the copies already
// in the folder and the diagrams whose header could not be restated. A diagram needs a copy when a
// zoom past 100 % shows it from one (shownCopy: with a known size, not unscalable, a name that
// gives a copy) and the record does not hold it yet (a step's second visit is instant). At or below
// 100 % nothing needs one — shownCopy decides where 100 % is. DIAGRAMS that are not an array read
// as empty; a FACTOR that is not a positive finite number — null, the glue's Fit, included — needs
// no copy of anything.
export function copiesNeeded(diagrams, factor, record) {
  const needed = [];
  for (const diagram of Array.isArray(diagrams) ? diagrams : []) {
    const copy = shownCopy(diagram, factor, record);
    if (copy !== null && !record.written.has(copy)) needed.push({ name: diagram.name, copy });
  }
  return needed;
}

// shownPicture(DIAGRAM, FACTOR, RECORD): the file in the render folder a diagram is shown from at
// FACTOR, and the element box it is sized to (`size`, as scaledSize gives it; null leaves the
// image unsized). At or below 100 % it is the original file, sized by the factor. Past 100 % it is
// the copy shownCopy names, sized by the factor — or the original file unsized when there is none
// to show from: never a grown box around the unscaled picture.
export function shownPicture(diagram, factor, record) {
  if (!past100(factor)) return { file: diagram.name, size: scaledSize(diagram, factor) };
  const copy = shownCopy(diagram, factor, record);
  if (copy === null) return { file: diagram.name, size: null };
  return { file: copy, size: scaledSize(diagram, factor) };
}

// afterEnsure({ live, written, ensured, now }): what a render does once it ensured a folder's copies
// at ENSURED and its await returned — LIVE: the preview is still the one on show; WRITTEN: every
// copy is in the folder; NOW: the factor in force at that moment. "show": the folder is shown;
// "leave": the preview is no longer live, whatever became of the write — the zoom state is not
// touched; "again": the factor moved while the write awaited — the factor now in force is ensured
// before the folder is shown; "fit": the write failed — the zoom falls back to Fit rather than
// show a folder without the copies of its factor.
export function afterEnsure({ live, written, ensured, now }) {
  if (!live) return "leave";
  if (now !== ensured) return "again";
  if (!written) return "fit";
  return "show";
}

// afterZoomClick({ live, current, sameRender, written }): what a click does once the task that
// wrote its copies returned — LIVE: the preview is still the one on show; CURRENT: no newer click
// and no Fit came since (the click token still orders it); SAMERENDER: the folder the copies were
// written into is still the one on show; WRITTEN: every copy the click needs is in the folder.
// Three answers, each read on its own. move: all four hold — the factor goes to the click's target
// and the target is cleared. release: the click is still the latest one and will not move, its
// write having failed or the folder under it having been swapped — the factor stays exactly where
// it was (never Fit) and the target is cleared, so the next click steps from the factor in force.
// takeBack: the preview is live and the folder under the write was swapped — the copies this task
// wrote are orphans in a folder on its way out, and it takes them back. A preview that is no
// longer live gets all three false, whatever became of the write and the folder: a write it left
// behind moves nothing, releases nothing and deletes nothing, and the factor in force is the next
// Preview's to inherit. A click that is no longer the latest is never released: the target is the
// newer click's.
export function afterZoomClick({ live, current, sameRender, written }) {
  const move = live && current && sameRender && written;
  return { move, release: live && current && !move, takeBack: live && !sameRender };
}

// --- The live refresh -----------------------------------------------------------------------------

// A file change is rendered this long after the last event of its burst: the watch reports edits
// in batches, and a save is often several of them.
export const RENDER_DEBOUNCE_MS = 500;

// The preview re-renders when Herdr switches between light and dark; the app reports no
// settings-change callback, so the glue polls the appearance this often while a preview is shown.
export const APPEARANCE_POLL_MS = 1000;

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

// renderFolderToDrop(CURRENT, PREVIOUS, SHOWN): the folder a finished render deletes. CURRENT is
// the folder the render wrote into (null when it never got one), PREVIOUS the folder of the same
// view copy that was on show until now. A render whose picture is now on show (SHOWN) deletes the
// previous one — the old picture goes exactly when the new one is there; a failed or abandoned one
// deletes its own, so the cache never keeps a folder nobody shows. The folder on show is never
// the one deleted.
export function renderFolderToDrop(current, previous, shown) {
  if (!shown) return current ?? null;
  return previous && previous !== current ? previous : null;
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
  const tag = svgTag(text);
  if (!tag) return null;
  const head = tag[0];
  const dim = (attr) => {
    const m = sizeAttributePattern(attr).exec(head);
    return m ? Number(m[2]) : null; // 2: the pattern's number group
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
// RENDER_TIMEOUT_MS). Built from the constant, so the message cannot name another number.
export const RENDER_TIMEOUT_MESSAGE =
  `The diagram took longer than ${RENDER_TIMEOUT_MS / 1000} seconds to render and was stopped.`;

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
