// Branches: the branch switcher of the active space's repository. A popup, opened three ways:
// by the status bar's branch label (above the bar), by its hotkey and by the palette (at the top
// of the window). A filter field; the branches grouped — the current one first with a mark, the
// other locals newest first, then origin, then the other remotes; and, when git refuses a switch,
// its reason in red under the list, which stays open for another choice. Type to filter, ↑/↓ to
// move, Enter to switch, Esc or a click beside to leave (the app's own).

import { View, div, svg } from "gpui-kit";
import { v_flex, h_flex, InputState, Input } from "gpui-base";
import { spaces, panes, theme, props, notify, closeOverlay, setShared, exec, checking } from "herdr";
import {
  SWITCH_TIMEOUT_MS,
  CHANGED_KEY,
  place,
  filterBranches,
  groupBranches,
  orderBranches,
  switchArgs,
  rowMarker,
  moveSelection,
  clampSelection,
  clipError,
} from "./logic.js";
import { resolveRepo, readBranches, readHead } from "./repo.js";

const TITLE = "Switch branch";

/** The last folder of a path, for a repository's name. */
const folderName = (path) => path.replace(/\/+$/, "").split("/").pop();

/** What went wrong, as one line: an Error's message, anything else as text. */
const reason = (e) => clipError(String(e?.message ?? e));

export default class Branches extends View {
  init(_props, cx) {
    this.filter = "";
    this.at = 0; // the highlighted row among the visible ones
    this.rows = []; // every branch in the list's order (orderBranches); empty until read
    this.repo = undefined; // undefined: still reading; null: nothing to switch (no repository); else { top, common }
    this.error = ""; // git's refusal of the last switch, shown under the list
    this.busy = false; // a git switch is running: Enter and clicks wait for it
    this.why = ""; // why there is no list (set by load), shown in its place
    this.input = InputState.new({ placeholder: "Filter branches…" });
    this.input.on("change", (_e, cx) => {
      this.filter = this.input.value();
      this.at = 0;
      cx.notify();
    });
    this.input.on("submit", (_e, cx) => this.choose(this.visible()[this.at], cx));
    this.handle = cx.focus_handle();
    this.handle.focus();
    // The filter field is drawn from the first frame, so the keyboard lands on it now. The stock
    // picker repeats the call a moment later in case the overlay took the focus back as it opened.
    this.input.focus();
    this.refocus = checking() ? null : cx.timer.after(600, () => this.input.focus());
    cx.spawn(async (cx) => this.load(cx));
  }

  // The host's dispose hook: the overlay closing stops the one timer of this copy.
  close() {
    if (this.refocus && !this.refocus.is_done()) this.refocus.cancel();
  }

  async load(cx) {
    // The same place the status bar's label resolves, through the same function (logic.js).
    const space = spaces().find((s) => s.active);
    // A space on another machine is out of scope for now, as its label says by staying stock:
    // nothing is asked of git there (its folder, asked of this machine, may be another repository).
    if (space?.machine) {
      this.repo = null;
      this.why = "Spaces on another machine are not supported yet.";
      cx.notify();
      return;
    }
    const cwd = place(space, panes()) || null;
    if (!cwd) {
      this.repo = null;
      cx.notify();
      return;
    }
    try {
      const repo = await resolveRepo(cwd);
      if (!repo) {
        this.repo = null;
        cx.notify();
        return;
      }
      const [rows, { head }] = await Promise.all([readBranches(repo.top), readHead(repo.top)]);
      this.repo = repo;
      this.rows = orderBranches(rows, head?.name ?? null);
    } catch (e) {
      // Not a switch git refused but a read that could not be made (git missing, a timeout,
      // output that makes no sense): the one kind of failure the list cannot explain itself.
      this.fail(`Could not read the branches of ${folderName(cwd)}: ${reason(e)}`);
      return;
    }
    cx.notify();
    // The list mounted after the field did: the keyboard may have been left on nothing.
    this.input.focus();
  }

  // The rows the filter leaves, in the list's order.
  visible() {
    return filterBranches(this.rows, this.filter);
  }

  // Closes this popup. Not named close(): the host calls that name as its dispose hook.
  dismiss() {
    closeOverlay(props().overlay);
  }

  // A failure the list cannot show a reason for: a toast, and the list closes.
  fail(body) {
    this.busy = false;
    notify({ title: TITLE, body, level: "error" });
    this.dismiss();
  }

  choose(row, cx) {
    if (this.busy || !row || !this.repo) return;
    const args = switchArgs(row, this.rows);
    // The current branch: nothing to run, the list just closes.
    if (!args) return this.dismiss();
    this.busy = true;
    this.error = "";
    cx.notify();
    cx.spawn(async (cx) => {
      let r;
      try {
        // One command, from the repository's root, with nothing sent to any terminal. No stash
        // and no checks before it: git's own refusal is what the list shows.
        r = await exec("git", args, { cwd: this.repo.top, timeout: SWITCH_TIMEOUT_MS });
      } catch (e) {
        // git not found, a timeout, a folder gone: a failure git did not explain.
        this.fail(`Could not switch to ${row.name}: ${reason(e)}`);
        return;
      }
      this.busy = false;
      if (r.code === 0) {
        // The label re-reads now (it listens for this) rather than when the .git watch fires.
        if (!checking()) setShared(CHANGED_KEY, Date.now());
        this.dismiss();
        return;
      }
      const refusal = clipError(r.stderr || r.stdout);
      if (refusal) {
        // git refused (a dirty tree, a branch checked out in another worktree): its words, in
        // the list, which stays open so another branch can be chosen.
        this.error = refusal;
        cx.notify();
      } else {
        this.fail(`git switch ${row.name} exited with code ${r.code} and said nothing.`);
      }
    });
  }

  key(e, cx) {
    const k = e.key;
    const n = this.visible().length;
    if (k === "escape") return this.dismiss();
    if (k === "down" || k === "up") this.at = moveSelection(this.at, k === "down" ? 1 : -1, n);
    // Enter also arrives through the input's submit; whichever gets it first does the work and
    // the other finds the switch running or the popup closed.
    else if (k === "enter") return this.choose(this.visible()[this.at], cx);
    else return;
    cx.stop_propagation();
    cx.notify();
  }

  header(t, text) {
    return h_flex().flex_none().px(10).pt(6).pb(2).text_size(11).font_semibold().text_color(t.dim).child(text);
  }

  row(r, sel, t) {
    const marker = rowMarker(r);
    return h_flex()
      .id(`br-${r.name}`)
      .h(28)
      .flex_none()
      .px(10)
      .gap(8)
      .items_center()
      .rounded(7)
      .cursor_pointer()
      .when(r === sel, (el) => el.bg(t.hover))
      .hover((s) => s.bg(t.hover))
      .on_click((_e, cx) => this.choose(r, cx))
      // The current branch's mark, where the other rows keep an equal gap so names line up.
      .child(r.current ? svg("mods/workspace-chrome/check.svg").size(12).flex_none().text_color(t.accent) : div().w(12).flex_none())
      .child(div().flex_1().min_w(0).truncate().text_color(t.foreground).child(r.name))
      .when(Boolean(marker), (el) => el.child(div().flex_none().text_size(11).text_color(t.muted).child(marker)));
  }

  // What the list shows instead of rows.
  empty() {
    if (this.why) return this.why;
    if (this.repo === undefined) return "Loading…";
    if (this.repo === null) return "Not a git repository.";
    return this.filter ? "No matching branches." : "No branches.";
  }

  render(cx) {
    const t = theme();
    const rows = this.visible();
    // The filter may have hidden rows: the highlight stays on a row that is still shown.
    this.at = clampSelection(this.at, rows.length);
    const sel = rows[this.at];
    const list = [];
    for (const section of groupBranches(rows)) {
      // The current branch needs no header: its mark says it. The others are named by their group.
      if (section.key === "local") list.push(this.header(t, "Local"));
      else if (section.key === "remote") list.push(this.header(t, section.remote));
      for (const r of section.rows) list.push(this.row(r, sel, t));
    }
    const note = this.busy ? "Switching…" : this.repo ? folderName(this.repo.top) : "";
    return v_flex()
      .id("branches")
      .track_focus(this.handle)
      .size_full()
      .min_h(0)
      .p(12)
      .gap(8)
      .bg(t.popover)
      .text_size(13)
      .on_key_down((e, cx) => this.key(e, cx))
      .child(
        h_flex()
          .flex_none()
          .items_center()
          .justify_between()
          .child(div().text_size(13).font_semibold().text_color(t.foreground).child(TITLE))
          .when(Boolean(note), (el) => el.child(div().min_w(0).truncate().text_size(11).text_color(t.dim).child(note))),
      )
      .child(
        h_flex().h(36).flex_none().px(10).gap(8).items_center().rounded(9).border_1().border_color(t.accent).bg(t.background)
          .child(svg("mods/workspace-chrome/search.svg").size(15).text_color(t.dim))
          .child(Input.new(this.input).flex_1().h_full().text_size(12.8).text_color(t.foreground)),
      )
      .child(
        v_flex()
          .flex_1()
          .min_h(0)
          .overflow_y_scrollbar()
          .children(list)
          .when(rows.length === 0, (el) => el.child(div().px(10).py(6).text_color(t.dim).child(this.empty()))),
      )
      .when(Boolean(this.error), (el) => el.child(div().flex_none().text_size(12).text_color(t.blocked).child(this.error)));
  }
}
