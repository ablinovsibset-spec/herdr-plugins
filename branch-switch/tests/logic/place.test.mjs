// place: where a space is now, the folder the branch label and the branches popup both take the
// repository from. The stock mods' own rule (spaces, worktree, menu), so label and list agree.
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

  test("no terminal with a folder: the folder the space was made in", () => {
    assert.equal(place(space("s1", ["t1"], "/made/here"), [pane("t1", null)]), "/made/here");
    assert.equal(place(space("s1", [], "/made/here"), []), "/made/here");
  });

  test("neither a terminal folder nor a made-in folder: nothing to ask git about", () => {
    assert.equal(place(space("s1", ["t1"], ""), [pane("t1", null)]), "");
    assert.equal(place(undefined, []), undefined);
    assert.equal(place(null, []), undefined);
  });

  test("panes are read once by the caller and never changed", () => {
    const sp = space("s1", ["t1"], "/made/here");
    const ps = Object.freeze([Object.freeze(pane("t1", "/live/one"))]);
    assert.equal(place(sp, ps), "/live/one");
  });
});
