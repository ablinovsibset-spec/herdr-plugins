// The status bar's branch label, clickable: the whole edit the branch-switch plugin makes to a
// clone of the stock `workspace-status` mod. The clone's main.js creates this once in `init`,
// calls render() where the stock drew `label("branch", space.branch)`, and stop() from its
// close(cx) hook.
//
// What it adds to the stock text: the branch is read from git itself (the stock's space.branch
// only stands in until then, since what refreshes it is undocumented); `*` when the tree is
// dirty and `↑N ↓M` against the upstream; a chevron, a pointer cursor, a brighter hover and a
// "Switch branch" tooltip; a click opens the `branches` popup above the bar; and a button beside
// the name fetches every remote of the repository (a sync icon, a spinner while it runs, git's
// refusal as a toast), so the list sees branches that exist on the remotes without leaving Herdr.
// The label
// re-reads when the repository's git folder changes (a checkout, a commit, a fetch: the stock
// spaces sidebar's watch), when the active space or its first terminal moves, when the popup
// switched (its ping in shared state) and, gently, every minute in case the watch was reclaimed.
// A space on another machine keeps the stock label: no click, chevron or markers.

import { div, svg } from "gpui-kit";
import { panes, window, shared, watchFolder, openOverlay, notify, checking } from "herdr";
import { POPUP, CHANGED_KEY, place, dirtyMarker, abovePoint, labelAnchor, clipError } from "./logic.js";
import { resolveRepo, readHead, readDirty, fetchRemote } from "./repo.js";

// The watch is one call per batch of changes, limited app-wide and reclaimable: a slow fallback,
// the stock spaces sidebar's 60 s, and only while the window is in front.
const POLL_MS = 60000;
// After a batch, how long the rest of a burst (a checkout writes HEAD, the index, logs) may land.
const WATCH_PAUSE_MS = 150;

export class BranchLabel {
  // Made from the view's init, so `cx` is the AsyncContext that outlives a frame: a read that a
  // render asks for spawns from it. Nothing here needs a host call but the fallback poll.
  constructor(cx) {
    this.cx = cx;
    this.cwd = undefined; // the place the label is about (place() of the active space); null: no folder, undefined: the first render has not looked
    this.ping = null; // shared(CHANGED_KEY) at the last look
    this.info = undefined; // undefined: not read yet (the stock text shows); null: no repository (hidden); else what git said
    this.reading = false; // a read is running; a request meanwhile re-reads once more after it
    this.again = false;
    this.watching = null; // { common, pending }: the watch on the repository's git folder
    this.stopped = false; // stop() was called (the view is gone): a read still in flight ends without starting anything
    this.fetching = false; // a fetch is running: the button shows a spinner and takes no more clicks
    // During `herdr-app check` init runs for real with no window: no timer is left behind.
    this.poll = checking() ? null : cx.timer.every(POLL_MS, () => { if (window()?.visible) this.look(); });
  }

  // The view's close(cx) calls this: the watch and the poll stop with the copy, for good.
  stop() {
    this.stopped = true;
    this.stopWatch();
    if (this.poll && !this.poll.is_done()) this.poll.cancel();
    this.poll = null;
  }

  /**
   * The label's elements for the bar's children: none when the bar shows no branch (as the stock
   * adds none when space.branch is unset), else one row. Called on every render.
   *
   * @param {object} [space]          the active space (spaces().find(s => s.active))
   * @param {function} label          the stock bar's (icon, text) => row
   * @param {Record<string, string>} t  theme()
   */
  render(space, label, t) {
    // A space on another machine keeps the stock label: switching there is not supported yet.
    if (!space || space.machine) return this.stock(space, label);
    // The stock per-render memo (tabs, spaces): compare here, act only when something changed.
    const cwd = place(space, panes()) || null;
    const ping = shared(CHANGED_KEY) ?? null;
    if (cwd !== this.cwd) {
      // Another place: what was read no longer applies, so the stock text (Herdr's own word on
      // the new space) shows until git answered, and the old repository is no longer watched.
      this.cwd = cwd;
      this.ping = ping;
      this.info = undefined;
      this.stopWatch();
      this.look();
    } else if (ping !== this.ping) {
      // The same place, switched by the popup: what is shown stays while git is asked again.
      this.ping = ping;
      this.look();
    }
    if (this.info === null) return [];
    // Still reading: the stock text shows until git has answered (the stock bar's own behaviour).
    if (this.info === undefined) return this.stock(space, label);
    return [this.button(this.info, label, t)];
  }

  // What the stock bar drew: the icon and the branch Herdr reports, when it reports one.
  stock(space, label) {
    return space?.branch ? [label("branch", space.branch)] : [];
  }

  // The clickable label: the stock icon and name, the markers, the chevron.
  button(info, label, t) {
    const name = info.head.detached ? info.head.short : info.head.name;
    const dirty = dirtyMarker(info.dirty);
    // Only the non-zero halves, as syncMarker's rule; ↑ and ↓ coloured as the spaces sidebar does.
    const { ahead, behind } = info.counts ?? {};
    return label("branch", name)
      .id("branch-label")
      .cursor_pointer()
      .hover((s) => s.text_color(t.foreground))
      .tooltip("Switch branch")
      // `*` in the warning colour: the theme has no warning token, and the toast maps one to "working".
      .when(Boolean(dirty), (el) => el.child(div().flex_none().text_color(t.working).child(dirty)))
      .when(ahead > 0, (el) => el.child(div().flex_none().text_color(t.ansi2).child(`↑${ahead}`)))
      .when(behind > 0, (el) => el.child(div().flex_none().text_color(t.ansi1).child(`↓${behind}`)))
      .child(svg("mods/workspace-chrome/chevron-down.svg").size(11))
      .child(this.fetchButton(t))
      // The left button only: the popup opens above the bar, from the label's own box.
      .on_mouse_down("left", (e) => this.popup(e));
  }

  // The fetch button at the row's end: a sync icon; a spinner while the fetch runs. Its own mouse
  // down is stopped, so pressing it never opens the popup the label around it opens.
  fetchButton(t) {
    return div()
      .id("branch-fetch")
      .flex_none()
      .cursor_pointer()
      .hover((s) => s.text_color(t.foreground))
      .tooltip("Fetch branches")
      .on_mouse_down("left", (_e, cx) => {
        cx.stop_propagation();
        this.fetch();
      })
      .child(
        this.fetching
          ? svg("mods/workspace-chrome/spinner.svg").size(11).flex_none().text_color(t.dim).spin(900)
          : svg("mods/my-workspace-status/branch-sync.svg").size(11).flex_none(),
      );
  }

  // Fetches every remote of the repository shown (fetchRemote, one at a time — further clicks
  // wait for the running one): branches that exist on the remotes reach the list, and the label's
  // markers follow on their own through the git-folder watch. Success is silent: nothing changed
  // means nothing to say, and new refs announce themselves to the label. A refusal is a toast
  // with git's own words — the one place a fetch can speak from, the label has no error line.
  fetch() {
    if (this.fetching || !this.info) return;
    const top = this.info.top;
    this.fetching = true;
    this.cx.spawn(async (cx) => {
      let r = null;
      try {
        r = await fetchRemote(top);
      } catch (e) {
        notify({ title: "Fetch", body: `Could not fetch: ${clipError(String(e?.message ?? e))}`, level: "error" });
      }
      if (r && r.code !== 0) {
        const why = clipError(r.stderr || r.stdout);
        notify({ title: "Fetch", body: why || `git fetch exited with code ${r.code}.`, level: "error" });
      }
      this.fetching = false;
      cx.notify();
    });
  }

  popup(e) {
    const anchor = labelAnchor(e);
    // Every field explicit: whether openOverlay merges mod.json's overlay is undocumented, and
    // the label wants the popup above the bar, not at the top as mod.open places it.
    openOverlay({
      mod: "branches",
      kind: "popup",
      at: anchor ? abovePoint(anchor, POPUP.height) : "pointer",
      width: POPUP.width,
      height: POPUP.height,
    });
  }

  // Reads the place's git again: one read at a time, however many triggers asked meanwhile (a
  // watch batch, the ping and a space change often come together).
  look() {
    if (this.stopped) return;
    if (this.reading) {
      this.again = true;
      return;
    }
    if (this.cwd === null) {
      // No folder to ask about.
      this.info = null;
      this.stopWatch();
      return;
    }
    this.reading = true;
    this.cx.spawn(async (cx) => {
      try {
        do {
          this.again = false;
          await this.read();
        } while (this.again);
        cx.notify();
      } finally {
        this.reading = false;
      }
    });
  }

  // One read: the repository of the place, then HEAD and the markers. What it found is kept only
  // while the place shown is still the one it asked about (the space may have changed meanwhile;
  // the look that noticed sets `again`, so the new place is read next).
  async read() {
    const cwd = this.cwd;
    let info;
    try {
      const repo = await resolveRepo(cwd);
      if (!repo) info = null;
      else {
        const [{ head, counts }, dirty] = await Promise.all([readHead(repo.top), readDirty(repo.top).catch(() => null)]);
        // A repository git would not say where HEAD is has nothing to show either.
        info = head ? { ...repo, head, counts, dirty } : null;
      }
    } catch {
      // git could not be asked (not installed, a folder gone, a timeout): the stock text shows
      // until the next trigger asks again. The label is not where a failure is announced.
      info = undefined;
    }
    if (this.stopped || this.cwd !== cwd) return;
    this.info = info;
    if (info) this.watch(info.common);
    else this.stopWatch();
  }

  // Watches the repository's git folder (the common dir: where HEAD and the refs live, a linked
  // worktree's is the main checkout's .git) and re-reads on every batch of changes under it. The
  // stock spaces sidebar's loop; each call watches one batch, so it is started again each time.
  watch(common) {
    if (this.stopped || this.watching?.common === common) return;
    this.stopWatch();
    if (checking()) return;
    const pending = watchFolder(common);
    this.watching = { common, pending };
    this.cx.spawn(async (cx) => {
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
          this.look();
        }
      } catch {
        // The watch was refused (the app-wide limit) or ended: the fallback poll asks again, and
        // the next read starts a fresh watch.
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
