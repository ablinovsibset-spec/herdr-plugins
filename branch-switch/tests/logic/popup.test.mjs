// abovePoint / labelAnchor: where the branch label opens the branches popup. The status bar sits
// at the window's bottom edge and clamping of overlays is undocumented, so the popup's bottom edge
// is placed just above the bar from the label's own bounds (the win98 menu passes the same
// e.bounds straight into `at`: event positions and `at` are the same window pixels).
import { test, describe } from "node:test";
import assert from "node:assert/strict";
import { abovePoint, labelAnchor, POPUP, SWITCH_TIMEOUT_MS, CHANGED_KEY } from "../../mods/branches/logic.js";

describe("abovePoint", () => {
  test("the popup's bottom edge sits a small gap above the point, its left edge at the point's x", () => {
    assert.deepEqual(abovePoint({ x: 20, y: 700 }, 320), { x: 20, y: 374 });
    assert.deepEqual(abovePoint({ x: 20, y: 700 }, 320, 0), { x: 20, y: 380 });
    assert.deepEqual(abovePoint({ x: 20, y: 700 }, 320, 10), { x: 20, y: 370 });
  });

  test("never above the window's top edge: y stops at 0", () => {
    assert.deepEqual(abovePoint({ x: 20, y: 100 }, 320), { x: 20, y: 0 });
    assert.deepEqual(abovePoint({ x: 20, y: 326 }, 320), { x: 20, y: 0 });
  });

  test("never left of the window's edge: x stops at 0", () => {
    assert.deepEqual(abovePoint({ x: -5, y: 700 }, 320), { x: 0, y: 374 });
  });

  test("whole pixels: a scaled display reports fractions", () => {
    assert.deepEqual(abovePoint({ x: 20.4, y: 700.6 }, 320), { x: 20, y: 375 });
    assert.deepEqual(abovePoint({ x: 20.5, y: 700.4 }, 320), { x: 21, y: 374 });
  });
});

describe("labelAnchor", () => {
  test("the label's own box when it has been painted: its top-left corner, not where the pointer is", () => {
    const e = { bounds: { x: 10, y: 700, width: 80, height: 28 }, position: { x: 30, y: 710 } };
    assert.deepEqual(labelAnchor(e), { x: 10, y: 700 });
  });

  test("no bounds yet (the element was not painted): the pointer's window position stands in", () => {
    assert.deepEqual(labelAnchor({ position: { x: 30, y: 710 } }), { x: 30, y: 710 });
  });

  test("nothing to place by: null, and the view opens the popup at the pointer instead", () => {
    assert.equal(labelAnchor({}), null);
    assert.equal(labelAnchor({ bounds: null, position: null }), null);
    assert.equal(labelAnchor(undefined), null);
    assert.equal(labelAnchor(null), null);
  });
});

describe("what the label and the popup share", () => {
  test("POPUP: the popup's size, as mod.json's overlay declares it (≈360×320)", () => {
    assert.deepEqual({ ...POPUP }, { width: 360, height: 320 });
    assert.ok(Object.isFrozen(POPUP));
  });

  test("SWITCH_TIMEOUT_MS: explicit, above exec's 30 s default, within its 10 min cap", () => {
    assert.ok(Number.isInteger(SWITCH_TIMEOUT_MS));
    assert.ok(SWITCH_TIMEOUT_MS > 30000, "above the default");
    assert.ok(SWITCH_TIMEOUT_MS <= 600000, "at most the cap");
  });

  test("CHANGED_KEY: the shared-state key the popup pings the label through", () => {
    assert.equal(typeof CHANGED_KEY, "string");
    assert.ok(CHANGED_KEY.length > 0);
    assert.equal(CHANGED_KEY, "branch-switch.changed");
  });
});
