// The zoom and fit decisions the glue module consults: the ladder the −/+ buttons walk, the fit
// factor the Fit mode computes from the widest diagram and the panel width, and the element size
// a diagram is shown at for a factor. The decisions live in the logic module; the glue only
// performs them (reads the panel width, sets the image element's w/h).
import { test, describe } from "node:test";
import assert from "node:assert/strict";
import {
  ZOOM_LADDER, ZOOM_MIN, PREVIEW_PADDING_PX, RENDER_DEBOUNCE_MS, APPEARANCE_POLL_MS,
  zoomStep, fitFactor, widestDiagramWidth, scaledSize,
} from "../../mods/my-files/plantuml-preview-logic.js";

describe("ZOOM_LADDER", () => {
  test("the pinned steps of the ticket, smallest first", () => {
    assert.deepEqual(ZOOM_LADDER, [0.25, 0.5, 0.75, 1, 1.25, 1.5, 2, 3, 4]);
  });
});

describe("zoomStep", () => {
  test("+ moves to the next step above, from every step of the ladder", () => {
    for (let i = 0; i + 1 < ZOOM_LADDER.length; i++) {
      assert.equal(zoomStep(ZOOM_LADDER[i], 1), ZOOM_LADDER[i + 1], `+ from ${ZOOM_LADDER[i]}`);
    }
  });

  test("− moves to the next step below, from every step of the ladder", () => {
    for (let i = 1; i < ZOOM_LADDER.length; i++) {
      assert.equal(zoomStep(ZOOM_LADDER[i], -1), ZOOM_LADDER[i - 1], `− from ${ZOOM_LADDER[i]}`);
    }
  });

  test("+ is clamped at the top of the ladder, − at the bottom", () => {
    assert.equal(zoomStep(4, 1), 4, "+ from 400 % stays at 400 %");
    assert.equal(zoomStep(0.25, -1), 0.25, "− from 25 % stays at 25 %");
  });

  test("from a factor between two steps (a fit factor), each button takes the nearest step beyond it", () => {
    assert.equal(zoomStep(0.37, 1), 0.5, "+ from a fit of 37 % goes to 50 %");
    assert.equal(zoomStep(0.37, -1), 0.25, "− from a fit of 37 % goes to 25 %");
    assert.equal(zoomStep(1.1, 1), 1.25, "+ from 110 % goes to 125 %");
    assert.equal(zoomStep(1.1, -1), 1, "− from 110 % goes to 100 %");
  });

  test("a fit factor past the ends clamps", () => {
    assert.equal(zoomStep(0.1, -1), 0.25, "− below every step stays at 25 %");
    assert.equal(zoomStep(10, 1), 4, "+ above every step stays at 400 %");
    assert.equal(zoomStep(10, -1), 4, "− from above the ladder takes the top step below");
    assert.equal(zoomStep(0.1, 1), 0.25, "+ from below the ladder takes the bottom step");
  });

  test("a factor a hair off a step counts as at the step (fit ratios land next to steps by float noise)", () => {
    assert.equal(zoomStep(0.5 + 1e-12, 1), 0.75, "+ from 0.5 + noise is 75 %, not a skipped 50 %");
    assert.equal(zoomStep(0.5 - 1e-12, -1), 0.25, "− from 0.5 − noise is 25 %, not a skipped 50 %");
  });

  test("a factor that is not a finite number is read as 100 %", () => {
    assert.equal(zoomStep(NaN, 1), 1.25);
    assert.equal(zoomStep(undefined, -1), 0.75);
    assert.equal(zoomStep(Infinity, 1), 1.25);
    assert.equal(zoomStep(Infinity, -1), 0.75);
  });
});

describe("PREVIEW_PADDING_PX", () => {
  test("the body's padding, both sides of the picture area", () => {
    assert.equal(PREVIEW_PADDING_PX, 24); // the preview body is .p(12): 12 left + 12 right
  });
});

describe("ZOOM_MIN", () => {
  test("the ladder's smallest step", () => {
    assert.equal(ZOOM_MIN, 0.25);
  });
});

describe("fitFactor", () => {
  test("the largest factor ≤ 100 % that fits the natural width into the panel width minus padding", () => {
    // A 1000 px diagram in a 524 px panel: 524 − 24 = 500 available → 0.5.
    assert.equal(fitFactor(1000, 524), 0.5);
    // Not rounded to the ladder: fit is whatever factor fits.
    assert.equal(fitFactor(300, 324), 1); // exactly fitting → 100 %
    assert.ok(Math.abs(fitFactor(1170, 524) - 500 / 1170) < 1e-12, "the exact fitting factor");
  });

  test("a diagram narrower than the panel shows at 100 % — never blown up", () => {
    assert.equal(fitFactor(300, 900), 1);
    assert.equal(fitFactor(476, 500), 1); // 476 = exactly the available width → 1, not above
  });

  test("the padding is the panel's, subtracted before dividing", () => {
    // A 500-wide diagram in a 524 panel fits without the padding but not with it: only the
    // remaining 500 − 24 = 476 … no — available = 524 − 24 = 500, so it still fits at exactly
    // 100 %; a wider one scales down by the padded width.
    assert.equal(fitFactor(500, 524), 1);
    assert.ok(Math.abs(fitFactor(600, 524) - 500 / 600) < 1e-12, "available = panel − padding");
    assert.ok(Math.abs(fitFactor(1000, 324) - 300 / 1000) < 1e-12, "324 − 24 = 300 available");
  });

  test("degenerate inputs read as 100 %", () => {
    for (const width of [0, -3, NaN, undefined, Infinity]) {
      assert.equal(fitFactor(width, 524), 1, `natural width ${width}`);
    }
    for (const panel of [0, NaN, undefined]) {
      assert.equal(fitFactor(1000, panel), 1, `panel width ${panel}`);
    }
  });

  test("a panel narrower than the padding clamps the fit to the ladder minimum", () => {
    assert.equal(fitFactor(1000, 20), ZOOM_MIN);
    assert.equal(fitFactor(4000, 24), ZOOM_MIN);
  });
});

describe("widestDiagramWidth", () => {
  test("the widest of the file's diagrams wins — one fit factor for every diagram", () => {
    assert.equal(widestDiagramWidth([{ width: 300, height: 100 }, { width: 640, height: 480 }, { width: 120, height: 40 }]), 640);
    assert.equal(widestDiagramWidth([{ width: 300, height: 100 }]), 300);
  });

  test("diagrams without a known natural size are skipped; none known → null (shown unsized)", () => {
    assert.equal(widestDiagramWidth([{ width: null, height: null }, { width: 300, height: 100 }]), 300);
    assert.equal(widestDiagramWidth([{ width: null, height: null }]), null);
    assert.equal(widestDiagramWidth([]), null);
    assert.equal(widestDiagramWidth(undefined), null);
    for (const bad of [0, -5, NaN, "wide", Infinity]) {
      assert.equal(widestDiagramWidth([{ width: bad, height: 1 }]), null, `width ${bad}`);
    }
  });
});

describe("scaledSize", () => {
  test("a diagram's element size at a factor: both dimensions scale, the aspect ratio is kept", () => {
    assert.deepEqual(scaledSize({ width: 300, height: 200 }, 1), { width: 300, height: 200 });
    assert.deepEqual(scaledSize({ width: 300, height: 200 }, 2), { width: 600, height: 400 });
    assert.deepEqual(scaledSize({ width: 300, height: 200 }, 0.5), { width: 150, height: 100 });
    // A fit factor is rarely a neat fraction; the ratio must survive exactly.
    const at = scaledSize({ width: 1170, height: 390 }, 500 / 1170);
    assert.ok(Math.abs(at.width - 500) < 1e-9 && Math.abs(at.height - 500 * 390 / 1170) < 1e-9);
    assert.ok(Math.abs(at.width / at.height - 1170 / 390) < 1e-9, "the aspect ratio is kept");
  });

  test("a diagram without a known natural size cannot be scaled — null leaves it unsized", () => {
    assert.equal(scaledSize({ width: null, height: null }, 2), null);
    assert.equal(scaledSize(null, 2), null);
    assert.equal(scaledSize(undefined, 2), null);
  });

  test("a factor that is not a positive finite number scales nothing", () => {
    assert.equal(scaledSize({ width: 300, height: 200 }, 0), null);
    assert.equal(scaledSize({ width: 300, height: 200 }, -1), null);
    assert.equal(scaledSize({ width: 300, height: 200 }, NaN), null);
    assert.equal(scaledSize({ width: 300, height: 200 }, undefined), null);
    assert.equal(scaledSize({ width: 300, height: 200 }, Infinity), null);
  });
});

describe("RENDER_DEBOUNCE_MS", () => {
  test("the live refresh renders about half a second after a change", () => {
    assert.equal(RENDER_DEBOUNCE_MS, 500);
  });
});

describe("APPEARANCE_POLL_MS", () => {
  test("the preview notices a light/dark switch within this interval", () => {
    assert.equal(APPEARANCE_POLL_MS, 1000);
  });
});
