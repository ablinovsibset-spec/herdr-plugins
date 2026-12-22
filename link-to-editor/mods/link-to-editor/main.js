// The settings overlay of link-to-editor — the view the palette's "Link-to-editor: settings"
// (`mod.open`) opens. It shows the mode switch (external editor / Herdr), the editors found with
// the one that will open marked, "Detect again", and the custom command. Detection probes the
// machine when the overlay opens — reusing the cached detection for 30 minutes — and again on
// "Detect again"; the result lands in shared() with its time, where the link handler reads it
// (link.js). The keys are the spec's four `link-to-editor.*` names (logic.js).
//
// Mod hygiene: no side effects at module top level; `herdr-app check` renders this view for real
// (init included) with no window behind it — probing is guarded by `checking()`, so a check
// starts no editor and answers no probe. The probes are execs — test(1) for a bundle and its
// launcher, `command -v` for a PATH command, OpenIDE's `--version` (ticket #39: the mod
// runtime's fs/promises has no stat, and its calls are gated behind read roots the /Applications
// bundles cannot carry) — run in one spawned task; the view keeps no timer (the keyboard is
// never taken, so none is needed to get it back).
//
// The rows are the branches popup's shape: a check mark names the active choice, a click sets it,
// Esc leaves — the app's own Esc closes the popup, and the key handler does the same for the
// moments this copy holds the keyboard.

import { View, div, svg } from "gpui-kit";
import { v_flex, h_flex, InputState, Input } from "gpui-base";
import { checking, closeOverlay, exec, props, setShared, shared, theme, window } from "herdr";
import {
  COMMAND_KEY,
  DETECTED_KEY,
  EDITOR_KEY,
  MODE_KEY,
  PROBE_TIMEOUT_MS,
  detect,
  detectionFresh,
  pick,
} from "./logic.js";
import { PRESETS, TITLE, platformFind } from "./presets.js";

// OpenIDE's editions count as found only when their launcher prints its version — the spec's
// detection rule, and the one probe that runs the launcher itself (research #30 §5: the version
// print exits without starting the IDE). Every other probe only asks about existence — test(1)
// or command -v, never the editor.
const OPENIDE_IDS = new Set(["openide", "openide-pro"]);

// The launcher a probe answers for: OpenIDE's editions only through their version print, every
// other preset's launcher by the probe itself.
async function launcherFound(preset, launcher) {
  return !OPENIDE_IDS.has(preset.id) || (await versionPrints(launcher));
}

// --- The probes ------------------------------------------------------------------------------

// One question about a path, put to test(1): exit code 0 answers yes, a rejection or any other
// code answers no. The mod runtime's fs/promises has no stat, and its calls are gated behind
// read roots the /Applications bundles cannot carry (probed, ticket #39) — exec is ungated, so
// test(1) is the existence probe. It follows symlinks, as stat did.
async function testPath(flag, path) {
  try {
    return (await exec("test", [flag, path], { timeout: PROBE_TIMEOUT_MS })).code === 0;
  } catch { return false; }
}

// A preset's command on PATH, the sibling's fixed-string probe: the command names are developer
// data (presets.js), never user input, so the probe is one argv — never a shell string built
// from input.
async function commandOnPath(command) {
  try {
    const r = await exec("sh", ["-c", `command -v ${command}`, "le-lookup"], { timeout: PROBE_TIMEOUT_MS });
    return r.code === 0 && r.stdout.trim() !== "";
  } catch { return false; }
}

// OpenIDE's launcher prints its version and exits: the install check the spec names.
async function versionPrints(launcher) {
  try {
    return (await exec(launcher, ["--version"], { timeout: PROBE_TIMEOUT_MS })).code === 0;
  } catch { return false; }
}

// One probe per preset: what was found of it — the app (the bundle on macOS, the command
// elsewhere) and the launcher (the launcher inside the bundle, the command elsewhere). OpenIDE's
// editions are found only through their version print; an app without a working launcher stays
// an app-only find, and the handler opens without a position and hints at the launcher. The
// platform is `window()?.platform` — the vocabulary the runtime speaks ("macos", never
// "darwin"); null while a check runs, when nothing probes (find.other is the graceful read).
async function probePreset(preset, platform) {
  const spec = platformFind(preset, platform);
  try {
    if (spec.kind === "bundle") {
      const app = await testPath("-d", spec.bundle);
      const launcher = app && (await testPath("-f", spec.launcherPath)) &&
        (await launcherFound(preset, spec.launcherPath));
      // The resolved launcher path travels in the probe (ticket #39): decide() builds the launch
      // argv from it, so a click execs the bundle's own launcher — not a command word that may
      // not be on PATH. Without a found launcher there is no path to carry; the command branch
      // leaves the field unset — there the command word is the launcher.
      return launcher
        ? { id: preset.id, app, launcher, launcherPath: spec.launcherPath }
        : { id: preset.id, app, launcher };
    }
    const onPath = await commandOnPath(spec.command);
    const launcher = onPath && (await launcherFound(preset, spec.command));
    return { id: preset.id, app: onPath, launcher };
  } catch { return { id: preset.id, app: false, launcher: false }; }
}

// --- The overlay -----------------------------------------------------------------------------

export default class Settings extends View {
  init(_props, cx) {
    this.probing = false; // a probe run is out: "Detect again" spins and takes no more clicks
    this.found = []; // detect() over the cached probes — what the rows show
    this.handle = cx.focus_handle();
    this.handle.focus();
    this.command = InputState.new({
      placeholder: "subl {path}:{line}:{col}",
      value: typeof shared(COMMAND_KEY) === "string" ? shared(COMMAND_KEY) : "",
    });
    // The command saves as it is typed: setShared persists it (it survives a restart) and tells
    // the link handler — a click during typing reads the text as it stands.
    this.command.on("change", (_e, cx) => setShared(COMMAND_KEY, this.command.value()));
    this.command.on("submit", (_e, cx) => setShared(COMMAND_KEY, this.command.value()));
    this.readCache();
    // Detection runs when the overlay opens, unless the cache is fresh. Never during a check:
    // the probe would start no editor, but it would ask a machine that is not there.
    if (!checking() && !detectionFresh(shared(DETECTED_KEY), Date.now())) {
      cx.spawn(async (cx) => this.probe(cx));
    }
  }

  // What the rows show: the last detection, however old — a fresh one replaces it in a moment.
  readCache() {
    this.found = detect(shared(DETECTED_KEY)?.probes);
  }

  // One probe per preset, all at once; the cache lands in shared() with its time.
  async probe(cx) {
    if (this.probing || checking()) return;
    this.probing = true;
    cx.notify();
    const platform = window()?.platform;
    const probes = await Promise.all(PRESETS.map((p) => probePreset(p, platform)));
    this.probing = false;
    // The shared cache is what the link handler reads; setShared re-renders this copy with it.
    setShared(DETECTED_KEY, { at: Date.now(), probes });
    this.found = detect(probes);
    cx.notify();
  }

  setMode(mode, cx) {
    setShared(MODE_KEY, mode);
    cx.notify();
  }

  pinEditor(id, cx) {
    setShared(EDITOR_KEY, id);
    cx.notify();
  }

  // The editor that will open a click: the pinned preset when it was found, else the first found
  // — pick()'s rule, so the mark always names what a click does. Nothing pinned and nothing
  // found marks nothing.
  effective() {
    return pick(shared(EDITOR_KEY), this.found);
  }

  isMarked(effective, id) {
    if (!effective) return false;
    return effective.custom ? id === "custom" : effective.id === id;
  }

  // Closes this overlay. Not named close(): the host calls that name as its dispose hook.
  dismiss() {
    closeOverlay(props()?.overlay);
  }

  // Esc leaves: the app's own Esc closes the popup, and this copy does the same for the moments
  // it holds the keyboard (the row clicks never do).
  key(e) {
    if (e.key === "escape") this.dismiss();
  }

  section(t, text) {
    return h_flex().flex_none().px(8).pt(2).text_size(11).font_semibold().text_color(t.dim).child(text);
  }

  muted(t, text) {
    return div().flex_none().px(8).py(4).text_size(12).text_color(t.dim).child(text);
  }

  // The one choice row: a check mark names the active choice, a click sets it.
  row(t, id, label, marked, onClick) {
    return h_flex()
      .id(id)
      .h(26)
      .flex_none()
      .px(8)
      .gap(8)
      .items_center()
      .rounded(7)
      .cursor_pointer()
      .when(marked, (el) => el.bg(t.hover))
      .hover((s) => s.bg(t.hover))
      .on_click((_e, cx) => onClick(cx))
      .child(marked
        ? svg("mods/workspace-chrome/check.svg").size(12).flex_none().text_color(t.accent)
        : div().w(12).flex_none())
      .child(div().flex_1().min_w(0).truncate().text_color(t.foreground).child(label));
  }

  // The editors found, each with its label; the list carries its own height — the popup is as
  // tall as its content, and nine found editors must not push the command out.
  foundList(t, chosen) {
    if (this.found.length === 0) {
      return this.muted(t, this.probing ? "Looking for editors…" : "No editor found on this machine yet.");
    }
    return v_flex()
      .flex_none()
      .h(Math.min(this.found.length * 26, 148))
      .min_h(0)
      .overflow_y_scrollbar()
      .children(this.found.map((e) =>
        this.row(t, `editor-${e.id}`, e.preset.label, this.isMarked(chosen, e.id), (cx) => this.pinEditor(e.id, cx))));
  }

  commandField(t) {
    return h_flex()
      .h(30)
      .flex_none()
      .pl(8)
      .pr(4)
      .items_center()
      .rounded(8)
      .border_1()
      .border_color(t.border)
      .bg(t.background)
      .child(Input.new(this.command).flex_1().h_full().text_size(12).text_color(t.foreground));
  }

  // "Detect again": the probe run's one button, a spinner while it runs. The click's context
  // spawns the run and hands it a context of its own — the app's rule is to never keep a cx and
  // use it later, and the probes run for seconds before probe() notifies (init does the same).
  detectRow(t) {
    return h_flex()
      .id("detect-again")
      .h(26)
      .flex_none()
      .px(8)
      .gap(8)
      .items_center()
      .rounded(7)
      .cursor_pointer()
      .hover((s) => s.bg(t.hover))
      .on_click((_e, cx) => cx.spawn(async (cx) => this.probe(cx)))
      .child(this.probing
        ? svg("mods/workspace-chrome/spinner.svg").size(12).flex_none().text_color(t.dim).spin(900)
        : div().w(12).flex_none())
      .child(div().flex_1().text_color(t.foreground).child(this.probing ? "Detecting…" : "Detect again"));
  }

  render(_cx) {
    const t = theme();
    const mode = shared(MODE_KEY) === "herdr" ? "herdr" : "external";
    const chosen = this.effective();
    return v_flex()
      .id("link-to-editor-settings")
      .track_focus(this.handle)
      .size_full()
      .min_h(0)
      .p(10)
      .gap(4)
      .bg(t.popover)
      .text_size(12.8)
      .on_key_down((e) => this.key(e))
      .child(
        h_flex().flex_none().items_center().gap(8).px(8)
          .child(svg("mods/workspace-chrome/settings.svg").size(14).flex_none().text_color(t.dim))
          .child(div().text_size(13).font_semibold().text_color(t.foreground).child(TITLE)),
      )
      .child(this.section(t, "Open links in"))
      .child(this.row(t, "mode-external", "External editor", mode === "external", (cx) => this.setMode("external", cx)))
      .child(this.row(t, "mode-herdr", "Herdr", mode === "herdr", (cx) => this.setMode("herdr", cx)))
      .child(this.section(t, "Editors found"))
      .child(this.foundList(t, chosen))
      .child(this.row(t, "editor-custom", "Custom command", this.isMarked(chosen, "custom"), (cx) => this.pinEditor("custom", cx)))
      .child(this.commandField(t))
      .child(div().flex_none().px(8).text_size(10.5).text_color(t.dim)
        .child("{path} {line} {col} {repo} — the command line a click runs"))
      .child(this.detectRow(t));
  }
}
