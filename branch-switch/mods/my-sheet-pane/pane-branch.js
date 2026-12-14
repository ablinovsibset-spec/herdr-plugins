// The pane header's branch name, clickable: the whole edit the branch-switch plugin makes to a
// clone of the stock `sheet-pane` mod (the header of every pane). The clone's main.js creates this
// once in `init`, calls where() where the stock drew `folder · branch`, and stop() from its
// close(cx) hook. One copy per pane.
//
// What it adds to the stock text: the branch is read from git itself (the stock's p.branch only
// stands in until then, since what refreshes it is undocumented); `*` when the tree is dirty and
// `↑N ↓M` against the upstream; a chevron, a pointer cursor, a brighter hover and a "Switch branch"
// tooltip; a press focuses the pane (as the stock header does on click) and opens the `branches`
// popup for this pane's repository, hanging below the header. A short SHA instead of the name on a
// detached HEAD, so the way back to a branch is where the name was.
//
// The git reads are shared per worktree (readers.js): every pane in one repository shows one read,
// and one scan of the worktree serves them all. Each copy keeps its own watch on the repository's
// git folder and its own fallback poll, so the name updates after an external `git switch` in the
// terminal, after a switch from the popup (its ping in shared state) and, gently, every minute in
// case the watch was reclaimed. A pane without a folder (a mod pane), outside git, or in a space on
// another machine keeps the stock text: nothing to click, no chevron, no markers.

import { div, svg } from "gpui-kit";
import { h_flex } from "gpui-base";
import { home, layout, run, shared, spaces, watchFolder, window, checking, openOverlay } from "herdr";
import { POPUP, CHANGED_KEY, popupAnchor, eventBox, dirtyMarker, syncMarker } from "./logic.js";
import { resolveRepo } from "./repo.js";
import { attach, detach, look } from "./readers.js";

// The fallback when the watch was refused or reclaimed: the stock spaces sidebar's 60 s, and only
// while the window is in front.
const POLL_MS = 60000;
// After a batch, how long the rest of a burst (a checkout writes HEAD, the index, logs) may land.
const WATCH_PAUSE_MS = 150;
// The markers go first when the row runs out of room: they are hidden while the folder's name
// would be squeezed below this to make place for them.
const FOLDER_MIN = 48;
// The most the branch name takes before it truncates.
const NAME_MAX = 220;

/** The last folder of a path as the stock header writes it: `~` at home, `~/…` under it. */
function folder(cwd) {
  if (!cwd) return "";
  const h = home();
  return cwd === h ? "~" : cwd.startsWith(h + "/") ? "~" + cwd.slice(h.length) : cwd;
}

// The drawable area in window pixels, when the host's window object tells it.
function viewport() {
  try {
    return globalThis.window?.viewport_size?.() ?? null;
  } catch {
    return null;
  }
}

// The pane frame of the shown tab, as the stock pane mod finds it: the first unhidden tab block.
function paneFrame(node) {
  if (!node || node.hidden) return null;
  if (node.content?.tab && node.content.pane) return node.content.pane;
  let children = node.children ?? [];
  if (node.type === "stack") {
    const visible = children.filter((child) => !child.hidden);
    children = [visible.find((child) => child.id === node.active) ?? visible[0]];
  }
  for (const child of children) {
    const frame = paneFrame(child);
    if (frame) return frame;
  }
  return null;
}

/** Where the shown tab's pane headers sit: the popup opens on the terminal's side of them. */
function headerAt() {
  return paneFrame(layout())?.header?.position === "bottom" ? "bottom" : "top";
}

export class PaneBranch {
  // Made from the view's init: only the fallback poll needs a context here, and it gets its own
  // on every tick. Nothing here keeps one.
  constructor(cx) {
    this.cwd = undefined; // the place the name is about (the pane's cwd); null: no folder; undefined: no render yet
    this.tab = null; // the pane's tab: a copy reads only while its tab is shown
    this.remote = false; // the pane's space lives on another machine: the stock text stays
    this.ping = null; // shared(CHANGED_KEY) at the last look
    this.repo = undefined; // undefined: not resolved yet, or git could not be asked; null: no repository; else { top, common }
    this.reader = null; // the worktree's shared reader (readers.js), once attached
    this.watching = null; // { common, pending }: this copy's watch on the repository's git folder
    this.press = null; // the mouse event of the last press on the name, for where it landed
    this.stopped = false; // stop() was called (the pane is gone): nothing more is started
    this.fit = { room: 0, core: 0, sep: 0, marks: 0, name: "" }; // measured widths (FOLDER_MIN), for the current name
    // During `herdr-app check` init runs for real with no window: no timer is left behind.
    this.poll = checking() ? null : cx.timer.every(POLL_MS, (cx) => this.tick(cx));
  }

  // The view's close(cx) calls this: the watch and the poll stop with the copy, for good.
  stop() {
    this.stopped = true;
    this.stopWatch();
    if (this.poll && !this.poll.is_done()) this.poll.cancel();
    this.poll = null;
    detach(this, this.reader);
    this.reader = null;
  }

  // Reads again from a task of this copy (so the notify is this copy's own): what every trigger
  // that needs a context goes through.
  reread(reader, cx, fresh) {
    cx.spawn(async (cx) => {
      await look(reader, cx, { fresh });
      cx.notify();
    });
  }

  // The poll: a copy whose tab is shown, in a window in front, reads its worktree (a read that
  // just finished still counts), and tries its watch again when it was refused.
  tick(cx) {
    if (this.stopped || !this.shown() || window()?.visible === false) return;
    if (!this.reader) {
      // git could not be asked when the pane arrived here (not installed yet, a folder still being
      // written): ask where the repository is again.
      if (this.repo === undefined && this.cwd) this.resolve(this.cwd, cx);
      return;
    }
    this.watch(cx);
    this.reread(this.reader, cx, false);
  }

  // Whether this pane's tab is the one the active space shows: a copy of a hidden tab reads nothing.
  shown() {
    const active = spaces().find((s) => s.active);
    return Boolean(active?.tabs?.some((tab) => tab.id === this.tab && tab.active));
  }

  /**
   * The header's `folder · branch` element for a render: the stock text until git answered (and
   * whenever there is nothing to click), else the clickable name with its markers and chevron.
   *
   * @param {object} p      the pane (panes().find(p => p.pane === props().pane))
   * @param {object} t      theme()
   * @param {object} cx     the render's context
   */
  where(p, t, cx) {
    const cwd = p.cwd || null;
    const ping = shared(CHANGED_KEY) ?? null;
    if (cwd !== this.cwd || p.tab !== this.tab) {
      // Another place: what was read no longer applies, so the stock text (Herdr's own word on
      // the new place) shows until git answered, and the old worktree is no longer watched.
      this.cwd = cwd;
      this.tab = p.tab ?? null;
      this.ping = ping;
      this.remote = Boolean(spaces().find((s) => (s.tabs ?? []).some((tab) => tab.id === p.tab))?.machine);
      this.stopWatch();
      detach(this, this.reader);
      this.reader = null;
      this.repo = undefined;
      this.resolve(cwd, cx);
    } else if (ping !== this.ping) {
      // The same place, switched from the popup: what is shown stays while git is asked again.
      this.ping = ping;
      if (this.reader) this.reread(this.reader, cx, true);
    }
    const info = this.reader?.info;
    return info && !this.remote ? this.name(p, t, info) : this.stock(p);
  }

  // What the stock header drew: the folder and the branch Herdr reports, when it reports one.
  stock(p) {
    return div().flex_1().truncate().text_color(t.dim).child(p.branch ? `${folder(p.cwd)} · ${p.branch}` : folder(p.cwd));
  }

  // The clickable name: `~/repo · main * ↑2 ↓1 ⌄`, as the stock text stood (left, after the pane's
  // name). The folder's name gives way first (it is the one part that shrinks), then the markers
  // (hidden by FOLDER_MIN); only when the branch name alone fills the row does it truncate.
  name(p, t, info) {
    const text = info.head.detached ? info.head.short : info.head.name;
    if (text !== this.fit.name) this.fit = { room: 0, core: 0, sep: 0, marks: 0, name: text };
    const dirty = dirtyMarker(info.dirty);
    const { ahead, behind } = info.counts ?? {};
    const marks = this.markers(p, t, dirty, ahead, behind);
    const roomForMarks = this.fit.room >= FOLDER_MIN + this.fit.sep + this.fit.core + this.fit.marks;
    const tight = this.fit.room > 0 && this.fit.room < this.fit.sep + this.fit.core;
    return h_flex()
      .id(`pane-where-${p.pane}`)
      .flex_1()
      .min_w(0)
      .items_center()
      .text_color(t.dim)
      .overflow_hidden()
      .on_size_change((size, cx) => {
        if (size.width === this.fit.room) return;
        this.fit.room = size.width;
        cx.notify();
      })
      .child(div().id(`pane-folder-${p.pane}`).flex_initial().min_w(0).truncate().child(folder(p.cwd)))
      .child(
        div()
          .id(`pane-sep-${p.pane}`)
          .flex_none()
          .px(4)
          .on_size_change((size, cx) => this.grow("sep", size, cx))
          .child("·"),
      )
      .child(
        h_flex()
          .id(`pane-branch-${p.pane}`)
          // Shrinkable only when the name alone fills the row: then it truncates, as the last resort.
          .when(tight, (el) => el.flex_initial().min_w(0))
          .when(!tight, (el) => el.flex_none())
          .items_center()
          .cursor_pointer()
          .hover((s) => s.text_color(t.foreground))
          .tooltip("Switch branch")
          // A press is kept for where it landed (the name's own box: a click reports no position)
          // and kept from the header, which focuses the pane on click; the popup opens on the click.
          .on_mouse_down("left", (e, cx) => {
            this.press = e;
            cx.stop_propagation();
          })
          .on_click((_e, cx) => this.open(this.press, p, cx))
          .child(
            div()
              .id(`pane-name-${p.pane}`)
              .min_w(0)
              .max_w(NAME_MAX)
              .truncate()
              .on_size_change((size, cx) => this.grow("core", size, cx))
              .child(text),
          )
          .when(Boolean(marks) && roomForMarks, (el) => el.child(marks))
          .child(svg("mods/workspace-chrome/chevron-down.svg").size(11).flex_none()),
      );
  }

  // `*` in the working colour (the theme has no warning token, and the toast maps one to
  // "working"); ↑ and ↓ coloured as the spaces sidebar does. Only the non-zero halves, as
  // syncMarker's rule. null when there is nothing to mark.
  markers(p, t, dirty, ahead, behind) {
    if (!dirty && !(ahead > 0) && !(behind > 0)) return null;
    return h_flex()
      .id(`pane-marks-${p.pane}`)
      .flex_none()
      .items_center()
      .gap(3)
      .pl(5)
      .on_size_change((size, cx) => this.grow("marks", size, cx))
      .when(Boolean(dirty), (el) => el.child(div().flex_none().text_color(t.working).child(dirty)))
      .when(ahead > 0, (el) => el.child(div().flex_none().text_color(t.ansi2).child(syncMarker({ ahead, behind: 0 }))))
      .when(behind > 0, (el) => el.child(div().flex_none().text_color(t.ansi1).child(syncMarker({ ahead: 0, behind }))));
  }

  // A measured width for FOLDER_MIN: the natural width of a part only grows while the name stays
  // the same (a part that was squeezed never counts).
  grow(part, size, cx) {
    if (!(size.width > this.fit[part])) return;
    this.fit[part] = size.width;
    cx.notify();
  }

  // The click on the name (whose press was kept from the header around it, which would have focused
  // the pane on its own click): the pane is focused here — the keyboard is in it again once the
  // popup closed — and the popup opens for this pane's repository, hanging from the name's box.
  open(e, p, cx) {
    run("pane.focus", { pane: p.pane });
    const box = eventBox(e);
    // Every field explicit: whether openOverlay merges mod.json's overlay is undocumented, and
    // the header wants the popup at the name, not at the top as mod.open places it.
    openOverlay({
      mod: "branches",
      kind: "popup",
      at: box ? popupAnchor(box, { viewport: viewport(), headerAt: headerAt() }) : "pointer",
      width: POPUP.width,
      height: POPUP.height,
      props: { pane: p.pane },
    });
  }

  // Asks where the folder's repository is, then reads it: one copy, one reader (readers.js).
  resolve(cwd, cx) {
    if (cwd === null) {
      // No folder to ask about.
      this.repo = null;
      return;
    }
    cx.spawn(async (cx) => {
      let repo;
      try {
        repo = await resolveRepo(cwd);
      } catch {
        // git could not be asked (not installed, a folder gone, a timeout): the stock text shows
        // until the poll asks again. The header is not where a failure is announced.
        repo = undefined;
      }
      // The pane moved on meanwhile (its folder changed again, or it is gone): that look wins.
      if (this.stopped || this.cwd !== cwd) return;
      this.repo = repo;
      if (!repo) {
        cx.notify();
        return;
      }
      this.reader = attach(this, repo);
      this.watch(cx);
      await look(this.reader, cx, { fresh: true });
      cx.notify();
    });
  }

  // Watches the repository's git folder (the common dir: where HEAD and the refs live, a linked
  // worktree's is the main checkout's .git) and re-reads on every batch of changes under it, while
  // the pane's tab is shown. The stock spaces sidebar's loop; each call watches one batch, so it
  // is started again each time.
  watch(cx) {
    const common = this.reader?.common;
    if (this.stopped || !common || this.watching?.common === common) return;
    this.stopWatch();
    if (checking()) return;
    const pending = watchFolder(common);
    this.watching = { common, pending };
    cx.spawn(async (cx) => {
      let current = pending;
      try {
        for (;;) {
          await current;
          if (this.watching?.pending !== current) return; // stopped, or replaced by a newer watch
          // Watch again first so nothing is missed during the pause, then let the rest of the
          // burst land before one re-read.
          current = watchFolder(common);
          this.watching = { common, pending: current };
          await cx.sleep(WATCH_PAUSE_MS);
          if (this.watching?.pending !== current) return;
          // A copy whose tab is hidden reads nothing; the stock text is not on screen to be wrong.
          if (this.shown() && this.reader) this.reread(this.reader, cx, true);
        }
      } catch {
        // The watch was refused (the app-wide limit) or ended: the fallback poll asks again, and
        // starts a fresh watch.
      }
      if (this.watching?.pending === current) this.watching = null;
    });
  }

  stopWatch() {
    const w = this.watching;
    this.watching = null;
    w?.pending.cancel();
  }
}
