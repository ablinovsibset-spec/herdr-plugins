// Workspace spaces: stable colored avatars, worktrees under their checkout,
// grouped by machine when more than one is known. Click to switch, right-click for its menu, drag to reorder.

import { View, div, svg } from "gpui-kit";
import { v_flex, h_flex, ScrollHandle } from "gpui-base";
import { spaces, machines, panes, run, openOverlay, exec, hc, theme, shared, setShared, watchFolder, window, layout } from "herdr";
import { newSpace } from "./space-folder.js";

export default class Spaces extends View {
  // One machine's header, with the per-machine "+" (id machine-add-<m>): a new space on that
  // machine through the machine argument — a machine flow this plugin never patches.
  machineHead(m, connected, t, collapsed) {
    return h_flex().id(`machine-${m ?? "local"}`).h(28).flex_none().px(collapsed ? 0 : 8).gap(7).items_center().rounded(7)
      .text_size(12).text_color(t.dim)
      .when(connected, el => el.child(div().id(`machine-add-${m ?? "local"}`).flex_none().px(4).rounded(4).hover(s => s.bg(t.hover).text_color(t.foreground))
        .on_click((_e, cx) => { cx.stop_propagation(); run("space.new", { machine: m ?? "" }); }).child("+")))
      .child(div().size(6).rounded(3).flex_none().bg(connected ? t.ansi2 : t.dim));
  }

  // The "New space there" row of a machine with no spaces yet (id machine-new-<m>): the same
  // machine flow this plugin never patches.
  machineNew(m, t, collapsed) {
    return h_flex().id(`machine-new-${m ?? "local"}`).h(28).flex_none().px(collapsed ? 0 : 8).gap(7).items_center().rounded(7)
      .text_size(12).text_color(t.dim).hover(s => s.bg(t.hover).text_color(t.foreground))
      .on_click(() => run("space.new", { machine: m ?? "" }))
      .when(!collapsed, el => el.child(svg("mods/workspace-chrome/plus.svg").size(12)).child("New space there"));
  }

  render() {
    const t = theme();
    const sp = spaces();
    const collapsed = false;
    return v_flex().size_full().min_h(0).bg(t.chrome).text_size(13)
      .child(h_flex().h(31).pl(16).pr(10).items_center().justify_between().text_size(11.5).text_color(t.dim)
        .when(collapsed, el => el.pl(0).pr(0).justify_center())
        .when(!collapsed, el => el.child("Spaces"))
        .child(div().id("space-new").size(26).flex_none().flex().items_center().justify_center().rounded(6).hover(s => s.bg(t.hover).text_color(t.foreground))
          .on_click(() => newSpace()).child(svg("mods/workspace-chrome/plus.svg").size(14))))
      .child(this.machineHead(null, true, t, collapsed))
      .child(this.machineNew(null, t, collapsed))
      .children([]);
  }
}
