// plantuml-preview: the glue module of the Files hook — everything the thin marked block in main.js
// calls: the app API calls, the file access, the engine call and the image rendering. The decisions
// live in plantuml-preview-logic.js (pure, tested); this module only performs them. Written by the
// installer next to main.js (a relative import of the clone's own folder).
//
// Mod hygiene: no side effects at module top level (the app's check command runs a mod's
// initialization), engine calls and file writes are guarded by `checking()`, and every asynchronous
// step runs in a task the view spawned (`cx.spawn`) — the live refresh's debounce in a one-shot
// app timer (`cx.timer.after`), the appearance poll in a repeating one (`cx.timer.every`). The
// watch loop and its cancellations live here: the watch is cancelled when the preview is left and
// when another file is opened; a copy that closes has its pending watch calls cancelled and its
// tasks stopped by the app itself.
import * as fs from "fs/promises";
import { div, image } from "gpui-kit";
import { v_flex, h_flex } from "gpui-base";
import { appHome, checking, exec, readTextFile, settings, watchFolder } from "herdr";
import {
  engineArgs, engineLookup, isPlantUmlFile, isStaleRenderFolder, diagramOrder,
  renderErrorMessage, renderFolderName, renderFolderToDrop, svgNaturalSize,
  fitFactor, widestDiagramWidth, zoomStep, stepOrigin, copiesNeeded, shownPicture, rescaledSvg,
  afterEnsure, afterZoomClick,
  RENDER_ERROR_MAX_CHARS, RENDER_TIMEOUT_MESSAGE, RENDER_DEBOUNCE_MS, APPEARANCE_POLL_MS,
  PREVIEW_PADDING_PX,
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

// previewForget(VIEW): the view copy starts from Source again — the preview mode is state of the
// view copy for one open file, and every call of `show` resets it: another file, the tree
// (`show(null)`), a context switch. The preview's background work stops with the state: the watch is
// cancelled, the pending debounce and the appearance poll are cancelled. Runs as the first statement
// of `show`, before anything is read — a read that completes late (a file the user already left)
// finds no preview to reset — and needs no `cx` (the back button calls `show(null)` without one).
export function previewForget(view) {
  if (view.pp) stopPreviewWork(view.pp);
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

// previewBody(VIEW, THEME): the preview branch of the content area — the zoom row above the
// picture area, the diagrams stacked at the current factor, or the message of the moment
// (Rendering…, an engine error, a remote machine). While a preview is shown it is the content
// area's only child: the hook's content line chooses between this body and the stock editor branch.
// The element is built fresh on every render (a gpui element is consumed by the render that shows
// it); what persists on the view copy is the render's data, never an element. The zoom applies at
// build time: the factor is the chosen ladder step, or the fit factor computed from the widest
// diagram and the panel width last reported by on_size_change.
export function previewBody(view, t) {
  const pp = view.pp;
  if (!isLive(view, pp)) return div();
  if (pp.error !== null) return div().id("puml-preview").flex_1().min_h(0).p(PREVIEW_PADDING_PX / 2).text_color(t.dim).child(pp.error);
  return v_flex().id("puml-preview-pane").flex_1().min_h(0)
    .child(previewZoomRow(view, t))
    .child(previewDiagrams(view, pp, t));
}

// --- The preview's machinery: nothing below is exported; the block calls the five functions above

// previewZoomRow(VIEW, THEME): the −/+ /Fit row above the diagram, styled like the toggle. − and +
// walk the ladder (clamped at the ends), Fit returns to the fit factor.
function previewZoomRow(view, t) {
  const button = (id, label, press) =>
    div().id(id).cursor_pointer().rounded(7).px(8).py(2).text_size(12).text_color(t.dim)
      .hover(s => s.bg(t.hover)).on_click((_e, cx) => press(view, cx)).child(label);
  return h_flex().id("puml-zoom-row").flex_none().px(14).pt(2).pb(6).gap(6).items_center()
    .child(button("puml-zoom-out", "−", (v, cx) => previewZoom(v, cx, -1)))
    .child(button("puml-zoom-in", "+", (v, cx) => previewZoom(v, cx, 1)))
    .child(button("puml-zoom-fit", "Fit", previewZoomFit));
}

// previewDiagrams(VIEW, PP): the picture area — every diagram of the render on show stacked in
// file order, each image the file shownPicture picks for the factor in force and sized to the box
// it gives, scrollable in both directions. At or below 100 % the original file downscales into the
// box; past 100 % the shown file is the rescaled copy written into the render folder (the app's
// image element never draws an SVG above its stated size, so the copy's stated size is the element
// box's, and the picture grows). A diagram with no known size, one the folder could not rescale,
// or one with no copy to show from stays unsized — never a grown box with the unscaled picture
// pushed aside in it. The copies of the factor in force are in the folder before it is shown
// (adoptZoomCopies) and before a click moves the factor (previewZoom), so the file is always
// there. While the first render is still running there is nothing to show but the label. The
// area reports its size through on_size_change, so Fit follows the panel when it is resized. The
// area's padding is half PREVIEW_PADDING_PX on each side: Fit computes against the panel width
// minus all of it.
function previewDiagrams(view, pp, t) {
  if (pp.render === null) {
    return div().id("puml-preview").flex_1().min_h(0).p(PREVIEW_PADDING_PX / 2).text_color(t.dim).child(RENDERING_LABEL);
  }
  const factor = currentFactor(pp);
  const items = [];
  for (const diagram of pp.render.diagrams) {
    const { file, size } = shownPicture(diagram, factor, pp.render.record);
    // .flex_none() keeps the image at exactly the box .w/.h give it: gpui-kit.d.ts describes it
    // as preventing "a flex item from growing or shrinking". The stock pane mod and the win98 kit
    // size their icons this way (mods/pane/main.js, icon: `image(p.icon).w(size).h(size)
    // .flex_none()`; mods/win98/kit.js, icon), though other stock images leave it out. #17's
    // probes record that image(path) scales the whole picture into .w(px).h(px) and draws an
    // unsized one at its natural pixel size — so a box the layout enlarged would take the picture
    // up with it, past the chosen factor. It acts at every factor, not only past 100 %: the
    // picture area is a flex column. That Herdr's layout would in fact resize this image without
    // it was never probed; that part is a guess.
    let el = image(`${RENDER_ROOT}/${pp.render.name}/${file}`).flex_none();
    if (size !== null) el = el.w(size.width).h(size.height);
    items.push(el);
  }
  return v_flex().id("puml-preview-diagrams").flex_1().min_h(0).overflow_scrollbar()
    .on_size_change((box, cx) => previewPanelResized(view, box, cx))
    .p(PREVIEW_PADDING_PX / 2).gap(12).items_start().children(items);
}

// currentFactor(PP): the factor the diagrams are shown at right now — the chosen ladder step, or,
// in Fit mode, the largest factor ≤ 100 % at which the widest diagram of the file fits the panel
// width minus its padding. Without a known panel width or a known natural width there is nothing
// to fit against: 100 %.
function currentFactor(pp) {
  if (pp.factor !== null) return pp.factor;
  const widest = widestDiagramWidth(pp.render?.diagrams ?? []);
  if (widest === null || pp.panelWidth === null) return 1;
  return fitFactor(widest, pp.panelWidth);
}

// isLive(VIEW, PP): the preview PP is still the one this view copy shows — not reset, not
// replaced, not switched off. The path guard pins the invariant the callers rely on: a live
// preview always belongs to the open file (the hook nulls `view.pp` at the start of every `show`
// call, before the file changes), so no caller has to name the path. Every asynchronous step
// checks it around its awaits: a preview left while a step was pending must not touch the view
// afterwards.
function isLive(view, pp) {
  return !!pp && pp.on === true && view.pp === pp && pp.path === view.file;
}

// previewZoom(VIEW, CX, DIRECTION): one ladder step up (+1) or down (−1), clamped at the ends of
// the ladder. The step starts from the factor the latest unanswered click asked for (zoomTarget),
// or from the factor in force while no click is unanswered (stepOrigin; in Fit mode that is the
// fit factor) — so `+,+` is two steps and `+,−` the way back even while the first click's copies
// are still being written. A step the folder on show is ready for (copiesReady) moves the factor
// at once and clears the target. A step past 100 % that it is not ready for is shown from
// rescaled copies the render folder may not have yet: they are written first, into the render on
// show and its own record, and the factor moves only once they are there — the app's image
// element never draws an SVG above its stated size, so moving the factor first would show the
// picture unscaled, pushed aside in a grown box. The task captured the render at the click, and
// writes into that object only: whatever happened meanwhile, a copy lands in one folder's record
// or in none, never in another folder's. When the write returns, the logic module decides
// (afterZoomClick: live, current, sameRender, written) and the glue performs its three answers.
// move: the factor goes to the click's target and the target is cleared. release: the click is
// the latest one and will not move — the factor stays where it was, to Fit least of all, and the
// target is cleared. takeBack: the folder under the write was swapped, and the copies this task
// wrote into it are taken back. A preview that is no longer live gets all three false and does
// nothing at all.
function previewZoom(view, cx, direction) {
  const pp = view.pp;
  if (!isLive(view, pp)) return;
  const factor = zoomStep(stepOrigin(currentFactor(pp), pp.zoomTarget), direction);
  pp.zoomSeq += 1;
  const clickToken = pp.zoomSeq;
  const render = pp.render;
  if (!copiesReady(pp, factor)) {
    pp.zoomTarget = factor;
    cx.spawn(async taskCx => {
      const { copies, complete: written } = await writeZoomCopies(render, factor);
      const next = afterZoomClick({
        live: isLive(view, pp), current: clickToken === pp.zoomSeq, sameRender: pp.render === render, written,
      });
      if (next.move) {
        pp.factor = factor;
        pp.zoomTarget = null;
        taskCx.notify();
      } else if (next.release) {
        pp.zoomTarget = null;
      }
      if (next.takeBack) await takeBackCopies(render, copies);
    });
    return;
  }
  pp.factor = factor;
  pp.zoomTarget = null;
  cx.notify();
}

// copiesReady(PP, FACTOR): the factor can move to FACTOR without a write — nothing is on show yet
// (the first render ensures the copies before it shows the folder); or the render on show needs
// no copy for the step (copiesNeeded answers nothing: always at or below 100 %, where the original
// files downscale into the box — the logic module's threshold, not a guard here — and past it once
// every copy the step shows is in the folder). So the second visit to a step is instant, and only
// while its copy is really in the folder on show.
function copiesReady(pp, factor) {
  if (pp.render === null) return true;
  return copiesNeeded(pp.render.diagrams, factor, pp.render.record).length === 0;
}

// writeZoomCopies(RENDER, FACTOR): ensure the rescaled copies of RENDER's diagrams at FACTOR —
// every one its record still lacks (copiesNeeded) is written: the source file read again, its
// header restated at the factor (rescaledSvg), the copy written beside it. Each copy is recorded
// in RENDER's record, its own folder's, only once it is in the folder; a source whose header
// states no size marks its diagram unscalable there, and from then on it is shown unsized past
// 100 %. What comes back is what this one call did: `copies`, the copies it wrote into the
// folder, and `complete`, true when every copy the factor needs is there — false when a read or
// a write failed, or under `herdr-app check`, which writes nothing (the copies written before it
// stay recorded, they are in the folder). The preview is not this function's to ask about:
// whether it is still live, whether RENDER is still the one on show, each caller decides around
// its own await.
async function writeZoomCopies(render, factor) {
  const outcome = { copies: [], complete: false };
  if (checking()) return outcome;
  try {
    for (const { name, copy } of copiesNeeded(render.diagrams, factor, render.record)) {
      const rescaled = rescaledSvg(await readTextFile(`${render.folder}/${name}`, { on: null }) ?? "", factor);
      if (rescaled === null) { render.record.unscalable.add(name); continue; }
      await fs.writeFile(`${render.folder}/${copy}`, rescaled, "utf8");
      render.record.written.add(copy);
      outcome.copies.push(copy);
    }
  } catch {
    return outcome;
  }
  outcome.complete = true;
  return outcome;
}

// takeBackCopies(RENDER, COPIES): a click's task whose folder was swapped out from under its
// write takes back what that write put there — the copies unlinked and forgotten in the folder's
// record, and the folder removed if that emptied it. Best effort, every step: the folder may be
// gone already, and the drop the render that swapped it started (removeFolder) may be running
// beside this. The two end clean in every order of their race. The write landed before the drop's
// listing: either the take-back removes the copies first and the listing never sees them, or the
// drop lists them and finds them gone by their turn (removeFolder goes on: a gone file is nothing
// left to remove). The write landed between the drop's listing and its rmdir: the rmdir found the
// folder not empty and the drop gave up; the take-back removes the copies and then the empty
// folder. The write came after the drop: it failed, nothing landed, and what landed before is
// gone. Not covered: a write left behind by Source. A preview that is no longer live takes
// nothing back (afterZoomClick), so a copy that lands under a folder's drop stays there until a
// later drop lists it or the ten-minute sweep comes — the folder is the next preview's to carry
// and drop when it was the one on show, and nobody's when it was already outgoing.
async function takeBackCopies(render, copies) {
  for (const copy of copies) {
    try { await fs.unlink(`${render.folder}/${copy}`); } catch { /* gone already */ }
    render.record.written.delete(copy);
  }
  try { await fs.rmdir(render.folder); } catch { /* not empty: the drop still owns the rest */ }
}

// previewZoomFit(VIEW, CX): back to Fit — the factor is recomputed from the panel width the next
// time the body is built. The token moves too, so a zoom write still in flight cannot put its
// factor back after the person chose Fit; and the target is cleared, so the click after Fit steps
// from the fit factor, not from what an abandoned click asked for.
function previewZoomFit(view, cx) {
  const pp = view.pp;
  if (!isLive(view, pp)) return;
  pp.zoomSeq += 1;
  pp.factor = null;
  pp.zoomTarget = null;
  cx.notify();
}

// previewPanelResized(VIEW, BOX, CX): the picture area reported its size (on first layout and on
// every change). The report is in window pixels, the elements are sized in script units, and the
// person's zoom is the ratio between the two. Fit follows the panel: a changed width redraws the
// pane while Fit is active; with a chosen factor nothing moves, but the width is kept so a later
// Fit computes against it.
function previewPanelResized(view, box, cx) {
  const pp = view.pp;
  if (!pp || !pp.on) return;
  const width = box?.width;
  if (!Number.isFinite(width) || width <= 0) return;
  const units = width / (settings()?.zoom || 1);
  const changed = pp.panelWidth !== units;
  pp.panelWidth = units;
  if (changed && pp.factor === null) cx.notify();
}

// previewToggle(VIEW, CX): the click. To Preview: the render state starts fresh (no render on
// show, no error) while the zoom state survives a Source round trip of the same file — only a
// newly opened file resets it — and the render starts; the folder watch and the appearance poll
// start with it, unless the file lives on another machine: nothing here can be watched for it,
// and the render shows the message. The folder the previous preview of this file showed is
// carried over, for this preview's first render to drop once its own picture is on show. To
// Source: the stock editor shows again and the background work stops; a render still in flight
// becomes the no-op that cleans its folder, and a zoom write still in flight lands in the record
// of the folder it was started for — no longer the one on show, so it moves nothing.
function previewToggle(view, cx) {
  if (checking()) return;
  const pp = view.pp;
  if (isLive(view, pp)) {
    stopPreviewWork(pp);
  } else if (view.file) {
    const previous = pp && pp.path === view.file ? pp : null;
    view.pp = {
      path: view.file, on: true, error: null, busy: true, seq: 0, // busy: the first render is requested next
      render: null, // nothing on show: "Rendering…" until the first render installs its own
      // carriedFolder: the folder the previous preview of this file left on disk (the one it
      // showed, or the one that preview carried in turn); read until this preview's first picture
      // is on show.
      carriedFolder: previous ? previous.render?.folder ?? previous.carriedFolder : null,
      factor: previous ? previous.factor : null, panelWidth: previous ? previous.panelWidth : null,
      zoomSeq: 0, // the zoom's click token: orders rapid clicks, and outlives a re-render
      // zoomTarget: the factor the latest click asked for while its copies are still being written
      // (the next click steps from it, stepOrigin). Never inherited: an unanswered click does not
      // survive a Source round trip.
      zoomTarget: null,
      dark: settings()?.dark === true, dirty: false, watch: null, debounce: null, poll: null,
    };
    startRender(view, cx);
    if (!view.on) { startWatchLoop(view, cx); startAppearancePoll(view, cx); }
  }
  cx.notify();
}

// stopPreviewWork(PP): the preview's background work stops — `on` goes false first, so a render
// still in flight becomes the no-op that cleans its folder; then the watch is cancelled (its
// pending call resolves and the loop's next check ends it), and the pending debounce and the
// appearance poll are cancelled.
function stopPreviewWork(pp) {
  pp.on = false;
  if (pp.watch) { pp.watch.cancel(); pp.watch = null; }
  if (pp.debounce) { pp.debounce.cancel(); pp.debounce = null; }
  if (pp.poll) { pp.poll.cancel(); pp.poll = null; }
}

// parentDirOf(PATH): the file's folder, with the trailing slash ("docs/flow.puml" → "docs/",
// "flow.puml" → "" — the root itself).
function parentDirOf(path) {
  const slash = path.lastIndexOf("/");
  return slash === -1 ? "" : path.slice(0, slash + 1);
}

// startWatchLoop(VIEW, CX): while the preview is shown, watch the open file's folder and render
// when the file's own path changes — about half a second after the last event of a burst (the
// debounce); batches that name other paths are ignored. The loop ends when the preview is left or
// another file is opened (the state checks around every await), when the view closes (the app
// cancels a copy's pending watch calls and stops its tasks), and when the folder cannot be
// watched (a hand refresh — Source and back — still re-renders).
function startWatchLoop(view, cx) {
  const pp = view.pp;
  const path = view.file, root = view.root;
  if (!pp || !root) return;
  const watched = under(root, parentDirOf(path));
  const absolute = under(root, path);
  cx.spawn(async taskCx => {
    for (;;) {
      if (!isLive(view, pp)) return;
      let changed;
      try {
        pp.watch = watchFolder(watched);
        changed = await pp.watch;
      } catch { return; }
      pp.watch = null;
      if (!isLive(view, pp)) return;
      if (!changed.includes(absolute)) continue;
      scheduleDebouncedRender(view, taskCx);
    }
  });
}

// startAppearancePoll(VIEW, CX): the palette is chosen when a render starts, so a switch between
// light and dark while the preview is shown must start one. Nothing in the app announces the
// switch, so the poll compares the appearance this often for as long as the preview is shown
// (cancelled with it).
function startAppearancePoll(view, cx) {
  const pp = view.pp;
  pp.poll = cx.timer.every(APPEARANCE_POLL_MS, pollCx => {
    if (!isLive(view, pp)) return;
    const dark = settings()?.dark === true;
    if (pp.dark === dark) return;
    pp.dark = dark;
    if (rememberChange(pp)) return; // the render in flight is followed by one more, in the new palette
    scheduleImmediateRender(view, pollCx);
  });
}

// rememberChange(PP): a change arrived while a render is running. It is remembered (the running
// render is followed by one more) and never rendered in parallel; true when it was remembered.
function rememberChange(pp) {
  if (!pp.busy) return false;
  pp.dirty = true;
  return true;
}

// scheduleDebouncedRender(VIEW, CX): the open file changed — render about half a second after the
// last event of the burst; another event restarts the wait. While a render is in flight the
// change is remembered instead: the running render is followed by one more.
function scheduleDebouncedRender(view, cx) {
  const pp = view.pp;
  if (!pp || !pp.on) return;
  if (rememberChange(pp)) return;
  if (pp.debounce) pp.debounce.cancel();
  pp.debounce = cx.timer.after(RENDER_DEBOUNCE_MS, timerCx => {
    pp.debounce = null;
    startRender(view, timerCx);
  });
}

// scheduleImmediateRender(VIEW, CX): a re-render that needs no debounce (the appearance changed).
function scheduleImmediateRender(view, cx) {
  const pp = view.pp;
  if (!pp || !pp.on) return;
  if (rememberChange(pp)) return;
  if (pp.debounce) { pp.debounce.cancel(); pp.debounce = null; }
  startRender(view, cx);
}

// startRender(VIEW, CX): the spawned render of one request, and the notification when it ends.
function startRender(view, cx) {
  cx.spawn(async taskCx => {
    await runRender(view);
    taskCx.notify();
  });
}

// runRender(VIEW): one render, plus one more while changes arrived during it — each render
// consumes the changes that arrived during its run, so the panel ends on the last state of the
// file. The zoom survives: a render moves the factor in one case alone — adoptZoomCopies turns a
// factor past 100 % to Fit when its copies could not be written for the new folder. The run is
// busy from before its first render to after its last: a change that arrives meanwhile is
// remembered (rememberChange) by whoever sees it and never rendered in parallel — one engine
// process at a time, and the picture is always the last state's.
async function runRender(view) {
  const pp = view.pp;
  if (!isLive(view, pp)) return;
  pp.busy = true;
  try {
    await renderNow(view);
    while (isLive(view, pp) && pp.dirty) {
      pp.dirty = false;
      await renderNow(view);
    }
  } finally {
    pp.busy = false;
  }
}

// --- The render ----------------------------------------------------------------------------------

// lookupEngine(): what a render runs — the unpacked engine from the engine folder, else a plantuml
// on PATH (by name, never a resolved path), else the message saying what to install. PATH is probed
// only when the unpacked engine is missing: the probe is a process, and the order is fixed, so an
// unpacked engine never pays for it (once per render otherwise).
async function lookupEngine() {
  let unpacked = null;
  try {
    const names = await fs.readdir(`${appHome()}/${ENGINE_DIR}`);
    if (names.includes(ENGINE_EXECUTABLE)) unpacked = `${appHome()}/${ENGINE_DIR}/${ENGINE_EXECUTABLE}`;
  } catch { /* no engine folder: fall through to PATH */ }
  const onPath = unpacked ? null : await plantumlOnPath();
  return engineLookup(unpacked, onPath);
}

// plantumlOnPath(): "plantuml" when a plantuml is on PATH, else null. A fixed-string probe:
// "command -v plantuml" reaches sh as one argv element ("puml-lookup" is only the $0 name), never a
// shell string built from input. The "arguments only, never a shell" decision covers the engine
// render call; this PATH probe is the same shape by construction — nothing user-controlled is ever
// interpreted by a shell.
async function plantumlOnPath() {
  try {
    const found = await exec("sh", ["-c", "command -v plantuml", "puml-lookup"], { timeout: 5000 });
    return found.code === 0 && found.stdout.trim() !== "" ? "plantuml" : null;
  } catch {
    return null; // no sh, no plantuml
  }
}

// removeFolder(PATH): delete a render folder file by file — the app's file module has neither stat
// nor a recursive remove. Best effort: the ten-minute sweep comes back for anything left. A listed
// file that is gone by its turn was taken back by a click's task that wrote into the folder as it
// is being dropped (takeBackCopies): nothing left to remove, not a reason to stop — the rest of
// the listing goes, and the rmdir still runs.
async function removeFolder(path) {
  try {
    for (const name of await fs.readdir(path)) {
      try { await fs.unlink(`${path}/${name}`); } catch { /* already gone */ }
    }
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

// errorText(ERROR): the panel's message for a render the app's exec rejected — its own wording
// when the rejection reads like the timeout, otherwise the error's text, capped.
function errorText(error) {
  return /timed?\s?out/i.test(String(error))
    ? RENDER_TIMEOUT_MESSAGE
    : `PlantUML could not render this diagram: ${String(error).slice(0, RENDER_ERROR_MAX_CHARS)}`;
}

// newRender(FOLDER, NAME, DIAGRAMS): one render as the view copy keeps it — the folder the engine
// wrote into (an absolute path), its name (the path images load from), the diagrams in file order,
// and the record of the rescaled copies written into that folder since: `{ written, unscalable }`,
// two Sets, what the logic module's copiesNeeded reads. One object on purpose: a record is born
// with its folder, is written to only through the object it belongs to, is installed on the view
// copy in the same synchronous step as the folder and its diagrams, and goes with them — so a
// copy written into one folder is never accounted in another's record.
function newRender(folder, name, diagrams) {
  return { folder, name, diagrams, record: { written: new Set(), unscalable: new Set() } };
}

// adoptZoomCopies(VIEW, PP, RENDER): make RENDER ready to show, and show it — the one place a
// folder is installed on the view copy, in one synchronous step with its diagrams and its record.
// The invariant: a folder is never shown without the copies of the factor in force at the moment
// it is shown. The factor in force — a ladder step, or null in Fit — goes to the writer as it is:
// at or below 100 % copiesNeeded answers nothing (the logic module decides where 100 % is), the
// writer writes nothing, and the folder is shown as it is. Past 100 % the copies are written into
// RENDER's own folder and record, and after every await the factor is read again (afterEnsure
// decides each step): a click that moved it while the copies were being written is answered by
// ensuring the factor now in force; a write that failed turns the zoom to Fit — never a folder
// shown pointing at files that are not there; a preview that is no longer live is left as it is,
// the zoom state untouched: false comes back, the folder is the caller's to drop, and the factor
// the person chose survives a Source round trip. Between the last read of the factor and the
// install there is no await.
async function adoptZoomCopies(view, pp, render) {
  for (;;) {
    const factor = pp.factor;
    const { complete: written } = await writeZoomCopies(render, factor);
    const next = afterEnsure({ live: isLive(view, pp), written, ensured: factor, now: pp.factor });
    if (next === "leave") return false;
    if (next === "show") break;
    if (next === "fit") pp.factor = null; // "again": the loop takes the factor now in force
  }
  pp.render = render;
  return true;
}

// renderNow(VIEW): one render, in the spawned task. Guards first (machine, availability, engine),
// then the engine call into a fresh per-render folder, then the diagrams are collected from the
// folder (never from stdout: exec caps output at 8 MiB) and the folder is handed to
// adoptZoomCopies, which shows it once it holds the copies of the factor in force. The folder
// goes unless its picture is on show: a failed or abandoned render deletes its own, a successful
// one the previous render's of this copy (renderFolderToDrop decides which).
async function renderNow(view) {
  const pp = view.pp, path = view.file, root = view.root;
  if (!pp || pp.path !== path || !root) return;
  let folder = null, previous = null, shown = false;
  try {
    if (checking()) return;
    // A file that lives on another machine has no local engine for it.
    if (view.on) { pp.error = REMOTE_MESSAGE; return; }
    // A file that has vanished shows the stock wording (an open that already found it gone shows
    // it through the stock error element anyway).
    const text = await readTextFile(under(root, path), { on: null });
    if (!isLive(view, pp)) return;
    if (text === null) { pp.error = GONE_MESSAGE; return; }
    // What runs the render.
    const engine = await lookupEngine();
    if (engine.kind === "missing") { pp.error = engine.message; return; }
    // This copy's first render sweeps the renders older than ten minutes.
    const home = appHome(), renderRoot = `${home}/${RENDER_ROOT}`;
    if (pp.seq === 0) await sweepStale(renderRoot);
    const folderName = renderFolderName(Date.now());
    folder = `${renderRoot}/${folderName}`;
    await fs.mkdir(folder, { recursive: true });
    // The engine call: arguments only (never a shell, never stdin), SVG into the render folder,
    // the file's folder as the working directory so relative !includes resolve next to it.
    const call = engineArgs({ file: under(root, path), outDir: folder, dark: settings()?.dark === true });
    let result;
    try {
      result = await exec(engine.command[0], [...engine.command.slice(1), ...call.argv],
        { cwd: call.cwd, timeout: call.timeoutMs });
    } catch (error) {
      if (!isLive(view, pp)) return;
      pp.error = errorText(error);
      return;
    }
    // The picture belongs to the copy that asked for it; anything else deletes its folder.
    if (!isLive(view, pp)) return;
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
    // From here the render this copy showed before is the one that goes, once the new one is on
    // show: the folder on show, or — while this preview's first picture is not there yet — the
    // one carried over from the previous preview of the file. The zoom state survives into the
    // new folder: adoptZoomCopies ensures its copies before it installs the folder.
    previous = pp.render === null ? pp.carriedFolder : pp.render.folder;
    if (!(await adoptZoomCopies(view, pp, newRender(folder, folderName, diagrams)))) return;
    pp.error = null;
    pp.seq += 1;
    shown = true;
  } catch (error) {
    pp.error = errorText(error);
  } finally {
    const drop = renderFolderToDrop(folder, previous, shown);
    if (drop) await removeFolder(drop);
  }
}
