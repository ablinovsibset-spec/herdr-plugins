// The sheet sidebar of Herdr 0.1.20's stock main layout: one mod rendering four parts (top, spaces,
// agents, foot). A minimal excerpt of the stock sheet-side mod's main.js with the exact anchor lines:
// the herdr import (l.3) and the "New space" button of the spaces part (l.119) — the entry point this
// plugin patches. The ./agents.js, ./menus.js, ./spaces.js and ./sidebar.js imports of the stock file
// are trimmed: the excerpt imports nothing relative, so a clone of it checks standalone.

import { View, div, image } from "gpui-kit";
import { h_flex, v_flex, ScrollHandle } from "gpui-base";
import { agents, checking, keys, layout, openOverlay, props, run, spaces, theme, updates, window } from "herdr";
import { newSpace } from "./space-folder.js";

export default class SheetSide extends View {
  // The 26-px icon button the sheet sidebar's headings share. The "New space" one in spaceList below
  // passes `() => run("space.new")` as its action — the argument this plugin's patch swaps.
  button(t, id, glyph, label, action) {
    return h_flex().id(id).size(26).flex_none().items_center().justify_center().rounded(7)
      .text_color(t.dim).hover(s => s.bg(t.hover).text_color(t.foreground)).cursor_pointer().tooltip(label)
      .on_mouse_down("left", (_e, cx) => cx.stop_propagation()).on_click(action).child(icon(glyph, 15));
  }

  // The footer reads the focused space's machine (null on this computer) and opens this same mod as
  // the machines menu overlay. `mod.clone` rewrites that self-opening name to the clone's, so a clone
  // of sheet-side is NOT byte-identical to the stock mod — the plugin's reference file is built from
  // the clone's bytes. Another mod's overlay name (agentList below) is left alone by the rewrite.
  footer(t, narrow) {
    const machine = spaces().find(s => s.active)?.machine ?? null;
    const label = machine ?? "This computer";
    const openMachines = () => openOverlay({ mod: "my-sheet-side", kind: "popup", width: 220, height: 320,
      props: { menu: "machines" } });
    return this.button(t, "sheet-machines", machine ? "server" : "monitor", label, openMachines);
  }

  // The agents part's sort menu opens the agents mod as an overlay: a name `mod.clone` must not
  // rewrite (it is not this mod's own).
  agentList(t) {
    const sort = this.button(t, "sheet-agent-sort", "layers", "Sort agents: Grouped by space",
      () => openOverlay({ mod: "agents", kind: "popup", width: 200, height: 140, props: { sortMenu: true } }));
    return v_flex().size_full().min_h(0).text_size(13).child(sort);
  }

  // The spaces part: the "Spaces" heading with the new-space button — the entry point this plugin
  // patches. The per-machine entry points of the stock sheet-side live in spaces.js, not here.
  spaceList(t, narrow, mac, width) {
    const searchRow = mac && !narrow && !window()?.fullscreen;
    return v_flex().size_full().min_h(0).text_size(13)
      .when(searchRow, el => el.child(h_flex().flex_none().px(8).child(this.search(t, mac, width))))
      .child(this.heading(t, narrow ? "" : "Spaces").mt(1).mx(narrow ? 0 : 8)
        .when(narrow, el => el.justify_center().px(0))
        .child(this.button(t, "sheet-new-space", "plus", "New space", () => newSpace())))
      .child(v_flex().id("sheet-spaces").flex_1().min_h(0).px(narrow ? 0 : 8)
        .children([]));
  }

  render() {
    const t = theme();
    switch (this.part) {
      default: return this.spaces ? this.spaceList(t, false, false, 240) : div().size_full();
    }
  }
}
