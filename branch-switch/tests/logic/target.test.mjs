// popupTarget: which repository the branches popup lists. The pane its header named comes first (the
// header passes its own pane), then the pane that has the keyboard (the hotkey and the palette pass
// nothing), then the active space's first terminal — never the focused pane when a pane was named,
// never the space when a pane has the keyboard.
import { test, describe } from "node:test";
import assert from "node:assert/strict";
import { popupTarget } from "../../mods/branches/logic.js";

/** A space as spaces() lists it: tabs by id, active or not, its machine. */
function space(id, tabs, { active = false, machine = null } = {}) {
  return { id, tabs: tabs.map((tab) => ({ id: tab })), folder: "", machine, branch: null, active };
}

/** A pane as panes() lists it. */
function pane(id, tab, cwd, { focused = false } = {}) {
  return { pane: id, terminal: cwd === null ? null : `t-${id}`, tab, cwd, focused };
}

const ss = [space("s1", ["t1", "t2"], { active: true }), space("s2", ["t3"])];
const ps = [
  pane("p1", "t1", "/repo/a"),
  pane("p2", "t2", "/repo/b", { focused: true }),
  pane("p3", "t3", "/other/repo"),
];

describe("popupTarget", () => {
  test("a named pane: its folder, on this machine, and the space it lives in says which machine", () => {
    assert.deepEqual(popupTarget({ pane: "p1", ps, ss }), { cwd: "/repo/a", how: "pane", machine: null });
    assert.deepEqual(popupTarget({ pane: "p3", ps, ss }), { cwd: "/other/repo", how: "pane", machine: null });
  });

  test("a named pane wins over the focused one: the header of p1 lists p1's repository, whoever has the keyboard", () => {
    assert.deepEqual(popupTarget({ pane: "p1", ps, ss }).how, "pane");
    assert.deepEqual(popupTarget({ pane: "p2", ps, ss }), { cwd: "/repo/b", how: "pane", machine: null });
  });

  test("no pane named (the hotkey, the palette): the pane that has the keyboard", () => {
    assert.deepEqual(popupTarget({ ps, ss }), { cwd: "/repo/b", how: "focused", machine: null });
    assert.deepEqual(popupTarget({ pane: null, ps, ss }).how, "focused");
    assert.deepEqual(popupTarget({ pane: undefined, ps, ss }).how, "focused");
  });

  test("nothing named, nothing focused: the active space's first terminal", () => {
    const idle = [pane("p1", "t1", "/repo/a"), pane("p2", "t2", "/repo/b"), pane("p3", "t3", "/other/repo")];
    assert.deepEqual(popupTarget({ ps: idle, ss }), { cwd: "/repo/a", how: "space", machine: null });
  });

  test("a named pane that is gone, or has no folder (a mod pane): the next rule applies", () => {
    assert.deepEqual(popupTarget({ pane: "p-gone", ps, ss }).how, "focused");
    const mod = [...ps, pane("p-mod", "t1", null)];
    assert.deepEqual(popupTarget({ pane: "p-mod", ps: mod, ss }), { cwd: "/repo/b", how: "focused", machine: null });
  });

  test("a focused pane without a folder does not count: the next focused folder does, else the space", () => {
    const mod = [pane("p-mod", "t1", null, { focused: true }), pane("p1", "t1", "/repo/a"), pane("p3", "t3", "/other/repo")];
    assert.deepEqual(popupTarget({ ps: mod, ss }), { cwd: "/repo/a", how: "space", machine: null });
  });

  test("the machine of the space the chosen pane lives in, or of the active space: the popup says it does not switch there", () => {
    const remote = [space("s1", ["t1"], { active: true, machine: "box" })];
    assert.deepEqual(popupTarget({ pane: "p1", ps, ss: remote }), { cwd: "/repo/a", how: "pane", machine: "box" });
    assert.deepEqual(popupTarget({ ps: [pane("p1", "t1", "/repo/a", { focused: true })], ss: remote }).machine, "box");
    assert.deepEqual(popupTarget({ ps: [pane("p1", "t1", "/repo/a")], ss: remote }), { cwd: "/repo/a", how: "space", machine: "box" });
  });

  test("nothing to ask git about: null", () => {
    assert.equal(popupTarget({ ps: [], ss: [] }), null);
    assert.equal(popupTarget({ ps: [pane("p-mod", "t1", null)], ss }), null);
    assert.equal(popupTarget({ ps: [pane("px", "t-x", "/nowhere")], ss }), null); // a pane of no known space
  });

  test("defaults: no lists at all", () => {
    assert.equal(popupTarget({}), null);
    assert.equal(popupTarget(), null);
  });

  test("the lists are never changed", () => {
    const frozen = Object.freeze([Object.freeze(pane("p1", "t1", "/repo/a"))]);
    const spaces = Object.freeze([Object.freeze(space("s1", ["t1"], { active: true }))]);
    assert.deepEqual(popupTarget({ pane: "p1", ps: frozen, ss: spaces }), { cwd: "/repo/a", how: "pane", machine: null });
  });
});
