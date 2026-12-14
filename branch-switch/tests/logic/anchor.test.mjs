// popupAnchor / eventBox: where the branch name in a pane header opens the branches popup. A header
// at the top of its pane opens the popup below itself, over the terminal (above it is only the tab
// row); whether Herdr clamps overlays is undocumented, so the popup is placed from the name's own
// bounds and the window's viewport, never where it would hang off the window.
import { test, describe } from "node:test";
import assert from "node:assert/strict";
import { popupAnchor, eventBox, POPUP, SWITCH_TIMEOUT_MS, CHANGED_KEY, POPUP_GAP } from "../../mods/branches/logic.js";

/** A header at the top of the first pane of a window: 32 px tall under the 46 px tab row. */
const TOP = { x: 150, y: 46, width: 60, height: 32 };
/** The same in the lower pane of a split: the header around the window's middle. */
const LOW = { x: 150, y: 400, width: 60, height: 32 };
const WINDOW = { width: 1200, height: 800 };

describe("popupAnchor", () => {
  test("a header at the top: the popup hangs below it, a small gap under the header's bottom edge, its left edge at the name's", () => {
    assert.deepEqual(popupAnchor(TOP, { viewport: WINDOW }), { x: 150, y: 46 + 32 + POPUP_GAP });
    assert.deepEqual(popupAnchor(TOP, { viewport: WINDOW, gap: 0 }), { x: 150, y: 78 });
    assert.deepEqual(popupAnchor(TOP, { viewport: WINDOW, gap: 10 }), { x: 150, y: 88 });
  });

  test("a header at the top with no room below (a lower pane, a short window): the popup opens above the header instead", () => {
    // 400 + 32 + 6 + 320 = 758 fits in 800: still below.
    assert.deepEqual(popupAnchor(LOW, { viewport: WINDOW }).y, 438);
    // One pixel less room and it does not: above, the popup's bottom edge a gap over the header.
    assert.deepEqual(popupAnchor(LOW, { viewport: { width: 1200, height: 757 } }), { x: 150, y: 400 - POPUP_GAP - 320 });
    assert.deepEqual(popupAnchor(TOP, { viewport: { width: 1200, height: 200 } }), { x: 150, y: 0 });
  });

  test("a header at the bottom of its pane: the popup opens above it, below it when there is no room above", () => {
    const bottom = { x: 150, y: 462, width: 60, height: 32 };
    assert.deepEqual(popupAnchor(bottom, { viewport: WINDOW, headerAt: "bottom" }), { x: 150, y: 462 - POPUP_GAP - 320 });
    assert.deepEqual(popupAnchor({ x: 150, y: 20, width: 60, height: 32 }, { viewport: WINDOW, headerAt: "bottom" }), { x: 150, y: 58 });
    // Above is possible, even when below would fit too: the header's own side comes first.
    assert.deepEqual(popupAnchor({ ...TOP, y: 400 }, { viewport: WINDOW, headerAt: "bottom" }).y, 74);
  });

  test("it fits nowhere: clamped to the window's top rather than above it", () => {
    assert.deepEqual(popupAnchor({ x: 150, y: 150, width: 60, height: 32 }, { viewport: { width: 1200, height: 300 } }), { x: 150, y: 0 });
  });

  test("never past the window's right edge: the left edge moves left for the whole popup to show", () => {
    assert.deepEqual(popupAnchor({ x: 1000, y: 46, width: 60, height: 32 }, { viewport: WINDOW }), { x: 1200 - 360, y: 84 });
    // A window narrower than the popup: at the window's left edge.
    assert.deepEqual(popupAnchor({ x: 500, y: 46, width: 60, height: 32 }, { viewport: { width: 300, height: 800 } }), { x: 0, y: 84 });
    assert.deepEqual(popupAnchor({ x: -5, y: 46, width: 60, height: 32 }, { viewport: WINDOW }), { x: 0, y: 84 });
  });

  test("the popup's own size decides what fits: a short list needs less room", () => {
    assert.deepEqual(popupAnchor(LOW, { viewport: { width: 1200, height: 500 }, height: 50 }), { x: 150, y: 438 });
    assert.deepEqual(popupAnchor(LOW, { viewport: { width: 1200, height: 500 }, height: 320 }).y, 74);
    assert.deepEqual(popupAnchor({ x: 1000, y: 46, width: 60, height: 32 }, { viewport: WINDOW, width: 100 }), { x: 1000, y: 84 });
  });

  test("without a viewport (its size unknown) only the top and left edges are clamped", () => {
    assert.deepEqual(popupAnchor(TOP), { x: 150, y: 84 });
    assert.deepEqual(popupAnchor({ x: -5, y: 46, width: 60, height: 32 }, { viewport: null }), { x: 0, y: 84 });
  });

  test("a box without a size (the pointer's position stood in): the gap starts at the point", () => {
    assert.deepEqual(popupAnchor({ x: 150, y: 46 }, { viewport: WINDOW }), { x: 150, y: 46 + POPUP_GAP });
  });

  test("whole pixels: a scaled display reports fractions", () => {
    assert.deepEqual(popupAnchor({ x: 150.4, y: 46.6, width: 60, height: 31.6 }, { viewport: { width: 1200.5, height: 800.4 } }), { x: 150, y: 84 });
    assert.deepEqual(popupAnchor({ x: 150.5, y: 46.4, width: 60, height: 32 }, { viewport: WINDOW }), { x: 151, y: 84 });
    assert.deepEqual(popupAnchor({ x: 1000, y: 46, width: 60, height: 32 }, { viewport: { width: 1200.4, height: 800 } }), { x: 1200 - 360, y: 84 });
  });
});

describe("eventBox", () => {
  test("the name's own box when it has been painted: its top-left corner, width and height", () => {
    const e = { bounds: { x: 150, y: 46, width: 60, height: 32 }, position: { x: 170, y: 60 } };
    assert.deepEqual(eventBox(e), { x: 150, y: 46, width: 60, height: 32 });
  });

  test("no bounds yet (the element was not painted): a zero-size box at the pointer's window position", () => {
    assert.deepEqual(eventBox({ position: { x: 170, y: 60 } }), { x: 170, y: 60, width: 0, height: 0 });
  });

  test("bounds without a size read as a zero-size box", () => {
    assert.deepEqual(eventBox({ bounds: { x: 150, y: 46 } }), { x: 150, y: 46, width: 0, height: 0 });
  });

  test("nothing to place by: null, and the view opens the popup at the pointer instead", () => {
    assert.equal(eventBox({}), null);
    assert.equal(eventBox({ bounds: null, position: null }), null);
    assert.equal(eventBox(undefined), null);
    assert.equal(eventBox(null), null);
  });
});

describe("what the header and the popup share", () => {
  test("POPUP: the popup's size, as mod.json's overlay declares it (≈360×320)", () => {
    assert.deepEqual({ ...POPUP }, { width: 360, height: 320 });
    assert.ok(Object.isFrozen(POPUP));
  });

  test("SWITCH_TIMEOUT_MS: explicit, above exec's 30 s default, within its 10 min cap", () => {
    assert.ok(Number.isInteger(SWITCH_TIMEOUT_MS));
    assert.ok(SWITCH_TIMEOUT_MS > 30000, "above the default");
    assert.ok(SWITCH_TIMEOUT_MS <= 600000, "at most the cap");
  });

  test("CHANGED_KEY: the shared-state key the popup pings the headers through", () => {
    assert.equal(typeof CHANGED_KEY, "string");
    assert.ok(CHANGED_KEY.length > 0);
    assert.equal(CHANGED_KEY, "branch-switch.changed");
  });
});
