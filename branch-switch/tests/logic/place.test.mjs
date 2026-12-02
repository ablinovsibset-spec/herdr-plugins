// place: where a space is now, the folder the branch label and the branches popup both take the
// repository from: the cwd of the space's first shown terminal that has one — never space.folder
// and never the focused pane's cwd — so until a terminal with a folder exists there is nothing to
// ask git about (the label hides; the popup reports no repository), and label and list agree.
import { test, describe } from "node:test";
import assert from "node:assert/strict";
import { place } from "../../mods/branches/logic.js";

/** A space as spaces() lists it: tabs by id, its folder, whether it is shown. */
function space(id, tabs, folder) {
  return { id, tabs: tabs.map((tab) => ({ id: tab })), folder, machine: null, branch: null, active: true };
}

/** A pane as panes() lists it. */
function pane(tab, cwd) {
  return { pane: `pane-${tab}-${cwd}`, terminal: cwd === null ? null : `t-${tab}`, tab, cwd };
}

describe("place", () => {
  test("the live folder of the space's first terminal that has one", () => {
    const sp = space("s1", ["t1", "t2"], "/made/here");
    const ps = [pane("t1", "/live/one"), pane("t2", "/live/two")];
    assert.equal(place(sp, ps), "/live/one");
  });

  test("a pane without a folder (a mod pane) is skipped for the next terminal with one", () => {
    const sp = space("s1", ["t1", "t2"], "/made/here");
    const ps = [pane("t1", null), pane("t1", "/live/one"), pane("t2", "/live/two")];
    assert.equal(place(sp, ps), "/live/one");
  });

  test("only the space's own tabs count: another space's terminal is never the place", () => {
    const sp = space("s1", ["t1"], "/made/here");
    const ps = [pane("t9", "/elsewhere"), pane("t1", "/live/one")];
    assert.equal(place(sp, ps), "/live/one");
  });

  test("no terminal with a folder: nothing to ask git about — not the folder the space was made in", () => {
    assert.equal(place(space("s1", ["t1"], "/made/here"), [pane("t1", null)]), undefined);
    assert.equal(place(space("s1", [], "/made/here"), []), undefined);
    assert.equal(place(space("s1", ["t1"], ""), [pane("t1", null)]), undefined);
  });

  test("no space at all: nothing to ask git about", () => {
    assert.equal(place(undefined, []), undefined);
    assert.equal(place(null, []), undefined);
  });

  test("panes are read once by the caller and never changed", () => {
    const sp = space("s1", ["t1"], "/made/here");
    const ps = Object.freeze([Object.freeze(pane("t1", "/live/one"))]);
    assert.equal(place(sp, ps), "/live/one");
  });
});
