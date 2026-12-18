// plantuml-preview: the glue module of the Files hook — everything the thin marked block in main.js
// calls: the app API calls, the file access, the engine call and the image rendering. The decisions
// live in plantuml-preview-logic.js (pure, tested); this module only performs them. Written by the
// installer next to main.js (a relative import of the clone's own folder).
//
// Mod hygiene: no side effects at module top level (the app's check command runs a mod's
// initialization), engine calls and file writes are guarded by `checking()`, and every asynchronous
// step runs in a task the view spawned (`cx.spawn`). The watch loop is not here yet: a preview
// opened by this version is still re-rendered by hand — the live-refresh ticket opens the watch and
// owns its cancellations (the one place marked below).
import * as fs from "fs/promises";
import { div, image } from "gpui-kit";
import { v_flex, h_flex } from "gpui-base";
import { appHome, checking, exec, readTextFile, settings } from "herdr";
import {
  engineArgs, engineLookup, isPlantUmlFile, isStaleRenderFolder, diagramOrder,
  renderErrorMessage, renderFolderName, svgNaturalSize, RENDER_ERROR_MAX_CHARS,
  RENDER_TIMEOUT_MESSAGE,
} from "./plantuml-preview-logic.js";

// The messages of the preview (English interface strings, as elsewhere in Herdr).
const RENDERING_LABEL = "Rendering…";
const REMOTE_MESSAGE = "PlantUML preview works for files on this machine only";
const GONE_MESSAGE = "This file is no longer available";
const NO_OUTPUT_MESSAGE = "PlantUML rendered no diagram from this file.";

// The hidden render root at the app home's root, outside mods/: Herdr reloads a mod whenever a file
// in its folder is saved, and it loads images only from its home — so the per-render folders live
// here and nothing is ever written into the project.
const RENDER_ROOT = ".plantuml-preview";

// The engine folder the installer unpacks the pinned PlantUML build into (outside mods/ too).
const ENGINE_DIR = "plantuml-preview";
const ENGINE_EXECUTABLE = "plantuml";

// under(ROOT, PATH): the file's absolute path, the way the stock mod joins them.
function under(root, path) {
  return `${root.endsWith("/") ? root : root + "/"}${path}`;
}

// --- The hook's entry points (the marked block in main.js calls exactly these) -------------------

// previewIsPlantUml(VIEW): the toggle and the preview branch exist only for a PlantUML file —
// whatever the letter case of the five extensions.
export function previewIsPlantUml(view) {
  return isPlantUmlFile(view.file);
}

// previewForget(VIEW): the file's read completed, so the view copy starts from Source again — the
// preview mode is state of the view copy for one open file, and every newly opened file (and every
// return to the tree) resets it. Runs in `show`, in the spawned task, after the read.
export function previewForget(view) {
  // (The live-refresh ticket cancels this copy's watch and its debounce timer here.)
  view.pp = null;
}

// previewShown(VIEW): true while the view copy shows the preview of the file it was opened for.
// The path guard is what keeps a stale mode from showing another file's preview while it loads.
export function previewShown(view) {
  const pp = view.pp;
  return !!pp && pp.on === true && pp.path === view.file;
}

// previewToggleRow(VIEW, THEME, BARE): the header toggle — "Preview" while source is shown,
// "Source" while the diagram is shown. It sits right below the header row, aligned to its right
// edge and styled like the header (the header's builder chain is closed by the time the marked
// block runs, so a child of it is not reachable from here).
export function previewToggleRow(view, t, bare) {
  return h_flex().id("puml-preview-toggle-row").flex_none().px(14).pt(2).pb(6).justify_end().items_center()
    .child(div().id("puml-preview-toggle").cursor_pointer().rounded(7).px(8).py(2)
      .text_size(bare ? 12.5 : 12).text_color(t.dim)
      .hover(s => s.bg(t.hover))
      .on_click((_e, cx) => previewToggle(view, cx))
      .child(previewShown(view) ? "Source" : "Preview"));
}

// previewBody(VIEW, THEME): the preview branch of the content area — the stacked diagrams at their
// natural size, or the message of the moment (Rendering…, an engine error, a remote machine). The
// element is built fresh on every render (a gpui element is consumed by the render that shows it);
// what persists on the view copy is the render's data, never an element.
export function previewBody(view, t) {
  const pp = view.pp;
  if (!pp || pp.path !== view.file) return div();
  if (pp.error !== null) return div().id("puml-preview").flex_1().min_h(0).p(12).text_color(t.dim).child(pp.error);
  if (pp.diagrams !== null) {
    const items = [];
    for (const diagram of pp.diagrams) {
      let el = image(`${RENDER_ROOT}/${pp.folderName}/${diagram.name}`);
      if (diagram.width !== null) el = el.w(diagram.width).h(diagram.height);
      items.push(el);
    }
    return v_flex().id("puml-preview-diagrams").flex_1().min_h(0).overflow_scrollbar()
      .p(12).gap(12).items_start().children(items);
  }
  return div().id("puml-preview").flex_1().min_h(0).p(12).text_color(t.dim).child(RENDERING_LABEL);
}

// previewToggle(VIEW, CX): the click. To Preview: fresh state for the open file and a spawned
// render. To Source: the stock editor shows again; a render still in flight becomes a no-op that
// cleans its folder (its state object is the one marked off here).
export function previewToggle(view, cx) {
  if (checking()) return;
  const pp = view.pp;
  if (pp && pp.on && pp.path === view.file) {
    pp.on = false;
    pp.busy = false;
  } else if (view.file) {
    view.pp = { path: view.file, on: true, diagrams: null, folderName: null, error: null, busy: true, folder: null, seq: 0 };
    cx.spawn(async taskCx => {
      await renderNow(view);
      taskCx.notify();
    });
  }
  cx.notify();
}

// --- The render ----------------------------------------------------------------------------------

// lookupEngine(): what a render runs — the unpacked engine from the engine folder, else a plantuml
// on PATH (by name, never a resolved path), else the message saying what to install.
async function lookupEngine() {
  let unpacked = null;
  try {
    const names = await fs.readdir(`${appHome()}/${ENGINE_DIR}`);
    if (names.includes(ENGINE_EXECUTABLE)) unpacked = `${appHome()}/${ENGINE_DIR}/${ENGINE_EXECUTABLE}`;
  } catch { /* no engine folder: fall through to PATH */ }
  let onPath = null;
  try {
    const found = await exec("sh", ["-c", "command -v plantuml", "puml-lookup"], { timeout: 5000 });
    if (found.code === 0 && found.stdout.trim() !== "") onPath = "plantuml";
  } catch { /* no sh, no plantuml */ }
  return engineLookup(unpacked, onPath);
}

// removeFolder(PATH): delete a render folder file by file — the app's file module has neither stat
// nor a recursive remove. Best effort: the ten-minute sweep comes back for anything left.
async function removeFolder(path) {
  try {
    for (const name of await fs.readdir(path)) await fs.unlink(`${path}/${name}`);
    await fs.rmdir(path);
  } catch { /* a sibling copy may still hold it; the sweep retries later */ }
}

// sweepStale(PATH): the first render of a copy sweeps render folders older than ten minutes, by
// their names — the ten minutes keep one copy from deleting a sibling copy's fresh render.
async function sweepStale(path) {
  let names;
  try { names = await fs.readdir(path); } catch { return; }
  const now = Date.now();
  for (const name of names) {
    if (isStaleRenderFolder(name, now)) await removeFolder(`${path}/${name}`);
  }
}

// renderNow(VIEW): one render, in the spawned task. Guards first (machine, availability, engine),
// then the engine call into a fresh per-render folder, then the diagrams are collected from the
// folder (never from stdout: exec caps output at 8 MiB) and shown stacked at their natural size.
async function renderNow(view) {
  const pp = view.pp, path = view.file, root = view.root;
  if (!pp || pp.path !== path || !root) return;
  try {
    if (checking()) return;
    // A file that lives on another machine has no local engine for it.
    if (view.on) { pp.error = REMOTE_MESSAGE; return; }
    // A file that has vanished shows the stock wording (an open that already found it gone shows
    // it through the stock error element anyway).
    const text = await readTextFile(under(root, path), { on: null });
    if (!pp.on || view.file !== path) return;
    if (text === null) { pp.error = GONE_MESSAGE; return; }
    // What runs the render.
    const engine = await lookupEngine();
    if (engine.kind === "missing") { pp.error = engine.message; return; }
    // This copy's first render sweeps the renders older than ten minutes.
    const home = appHome(), renderRoot = `${home}/${RENDER_ROOT}`;
    if (pp.seq === 0) await sweepStale(renderRoot);
    const folder = `${renderRoot}/${renderFolderName(Date.now())}`;
    await fs.mkdir(folder, { recursive: true });
    // The engine call: arguments only (never a shell, never stdin), SVG into the render folder,
    // the file's folder as the working directory so relative !includes resolve next to it.
    const call = engineArgs({ file: under(root, path), outDir: folder, dark: settings()?.dark === true });
    let result;
    try {
      result = await exec(engine.command[0], [...engine.command.slice(1), ...call.argv],
        { cwd: call.cwd, timeout: call.timeoutMs });
    } catch (error) {
      if (!pp.on || view.file !== path) { await removeFolder(folder); return; }
      pp.error = /timed?\s?out/i.test(String(error))
        ? RENDER_TIMEOUT_MESSAGE
        : `PlantUML could not render this diagram: ${String(error).slice(0, RENDER_ERROR_MAX_CHARS)}`;
      return;
    }
    // The picture belongs to the copy that asked for it; anything else deletes its folder.
    if (!pp.on || view.file !== path) { await removeFolder(folder); return; }
    if (result.code !== 0) {
      pp.error = renderErrorMessage(result.code, result.stderr);
      return;
    }
    // The diagrams, from the output folder in file order — their data, not elements (the element
    // is built fresh on every render).
    const names = diagramOrder((await fs.readdir(folder)).filter(name => name.endsWith(".svg")));
    if (names.length === 0) { pp.error = NO_OUTPUT_MESSAGE; return; }
    const diagrams = [];
    for (const name of names) {
      const header = await readTextFile(`${folder}/${name}`, { on: null });
      const size = svgNaturalSize(header ?? "");
      diagrams.push({ name, width: size === null ? null : size.width, height: size === null ? null : size.height });
    }
    // Shown: only now does the previous render folder of this copy go.
    const previous = pp.folder;
    pp.folder = folder;
    pp.folderName = folder.split("/").pop();
    pp.diagrams = diagrams;
    pp.error = null;
    pp.busy = false;
    pp.seq += 1;
    if (previous) await removeFolder(previous);
  } catch (error) {
    if (pp) pp.error = /timed?\s?out/i.test(String(error))
      ? RENDER_TIMEOUT_MESSAGE
      : `PlantUML could not render this diagram: ${String(error).slice(0, RENDER_ERROR_MAX_CHARS)}`;
  } finally {
    if (pp) pp.busy = false;
  }
}
