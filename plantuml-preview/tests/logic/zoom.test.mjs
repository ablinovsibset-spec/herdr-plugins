// The zoom and fit decisions the glue module consults: the ladder the −/+ buttons walk (and the
// factor a click steps from), the fit factor the Fit mode computes from the widest diagram and
// the panel width, the element size a diagram is shown at for a factor, and the rescaled copies
// a zoom past 100 % shows (which diagrams still need one, a copy's name, its restated header,
// the file a diagram is shown from, what a render does after it ensured them, and what a click
// does after it wrote them). The decisions live in the logic module; the glue only performs them
// (reads the panel width, sets the image element's w/h, writes the copies).
import { test, describe } from "node:test";
import assert from "node:assert/strict";
import {
  ZOOM_LADDER, ZOOM_MIN, PREVIEW_PADDING_PX, RENDER_DEBOUNCE_MS, APPEARANCE_POLL_MS,
  zoomStep, stepOrigin, fitFactor, widestDiagramWidth, scaledSize, zoomCopyName, rescaledSvg, copiesNeeded,
  shownPicture, afterEnsure, afterZoomClick,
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

describe("stepOrigin", () => {
  test("a click during an unanswered click steps from the factor that click asked for, not from the factor in force", () => {
    // `+` at 100 % asked for 125 % and its copy is still being written: the factor in force is
    // still 100 %, yet the next `+` is the second step (150 %) and the next `−` the way back
    // (100 %).
    assert.equal(stepOrigin(1, 1.25), 1.25);
  });

  test("no unanswered click: the factor in force — a chosen step or the fit factor, not 100 % by default", () => {
    assert.equal(stepOrigin(1.5, null), 1.5);
    assert.equal(stepOrigin(0.37, null), 0.37);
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
    // A 500-wide diagram in a 524 px panel: 524 − 24 = 500 available, so it fits at exactly
    // 100 %; a 600-wide one in the same panel scales down by the padded width, 500 / 600.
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

describe("zoomCopyName", () => {
  test("the copy of a diagram's svg at a factor: <base>@<pct>.svg", () => {
    assert.equal(zoomCopyName("t.svg", 1.25), "t@125.svg");
    assert.equal(zoomCopyName("t_001.svg", 2), "t_001@200.svg");
    assert.equal(zoomCopyName("Diagram.svg", 4), "Diagram@400.svg");
    assert.equal(zoomCopyName("t.svg", 1.5), "t@150.svg");
    assert.equal(zoomCopyName("t.svg", 3), "t@300.svg");
  });

  test("the @ cannot collide with the engine's own diagram names", () => {
    // The engine writes <base>.svg and <base>_NNN.svg; the copy of <base>_001.svg keeps its
    // suffix and adds the @ before .svg, so diagramOrder's shape never sees a copy.
    assert.equal(zoomCopyName("flow_001.svg", 1.25), "flow_001@125.svg");
  });

  test("a name that is not an svg name, or a bad factor, has no copy", () => {
    for (const name of ["t.png", "t.svg.txt", "", null, undefined, 7]) {
      assert.equal(zoomCopyName(name, 1.25), null, `name ${JSON.stringify(name)}`);
    }
    for (const bad of [0, -1, NaN, Infinity, undefined, null]) {
      assert.equal(zoomCopyName("t.svg", bad), null, `factor ${bad}`);
    }
  });
});

describe("rescaledSvg", () => {
  // The engine's own header shape (1.2026.10): style rule AND attributes, plus a viewBox.
  const ENGINE_SVG = '<?xml version="1.0" encoding="UTF-8" standalone="no"?>'
    + '<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" version="1.1" '
    + 'data-diagram-type="SEQUENCE" style="width:118px;height:131px;" width="118px" height="131px" '
    + 'viewBox="0 0 118 131" zoomAndPan="magnify" preserveAspectRatio="none">'
    + '<g font-family="sans-serif"><text>hi</text></g></svg>';

  test("restates the header at the factor: the style rule and the attributes, nothing else", () => {
    const out = rescaledSvg(ENGINE_SVG, 1.25);
    assert.ok(out.includes('style="width:147.5px;height:163.75px;"'), "the style rule restated (a CSS width wins over the attribute)");
    assert.ok(out.includes('width="147.5px" height="163.75px"'), "the attributes restated");
    assert.ok(out.includes('viewBox="0 0 118 131"'), "the viewBox untouched — the geometry stays");
    assert.ok(out.startsWith('<?xml version="1.0"'), "everything before the svg tag is byte-identical");
    assert.ok(out.endsWith('<g font-family="sans-serif"><text>hi</text></g></svg>'), "the body after the tag is byte-identical");
  });

  test("a header with attributes but no style rule, with or without units, restates too", () => {
    const withUnits = rescaledSvg('<svg width="100px" height="50px" viewBox="0 0 100 50"><g/></svg>', 2);
    assert.ok(withUnits.includes('width="200px" height="100px"'), "units kept");
    const bare = rescaledSvg('<svg width="100" height="50" viewBox="0 0 100 50"><g/></svg>', 2);
    assert.ok(bare.includes('width="200" height="100"'), "no units invented");
  });

  test("a header with only a style rule restates it", () => {
    const out = rescaledSvg('<svg style="width:10px;height:10px" viewBox="0 0 10 10"/>', 3);
    assert.ok(out.includes('style="width:30px;height:30px"'));
  });

  test("a header that states no size, or half of the pair, restates nothing", () => {
    assert.equal(rescaledSvg('<svg viewBox="0 0 10 10"/>', 2), null, "viewBox only");
    assert.equal(rescaledSvg('<svg width="10" viewBox="0 0 10 10"/>', 2), null, "width without height");
    assert.equal(rescaledSvg('<svg height="10" viewBox="0 0 10 10"/>', 2), null, "height without width");
    assert.equal(rescaledSvg('<svg style="width:10px" viewBox="0 0 10 10"/>', 2), null, "style half");
  });

  test("a text without an svg tag, or a bad factor, restates nothing", () => {
    for (const text of ["not an svg", "", null, undefined, 42]) {
      assert.equal(rescaledSvg(text, 2), null, `text ${JSON.stringify(text)}`);
    }
    for (const bad of [0, -1, NaN, Infinity, undefined, null]) {
      assert.equal(rescaledSvg(ENGINE_SVG, bad), null, `factor ${bad}`);
    }
  });

  test("float noise in the restated numbers is rounded away", () => {
    const out = rescaledSvg('<svg width="118" height="131" viewBox="0 0 118 131"/>', 1.1);
    assert.ok(out.includes('width="129.8"'), "118 × 1.1 restates as 129.8, not 129.80000000000001");
  });
});

describe("copiesNeeded", () => {
  // One folder's record before a copy was written into it.
  const fresh = () => ({ written: new Set(), unscalable: new Set() });

  test("a diagram with a known size whose copy the folder lacks needs one: the file to read, the copy to write", () => {
    const diagrams = [{ name: "t.svg", width: 118, height: 131 }, { name: "t_001.svg", width: 640, height: 480 }];
    assert.deepEqual(copiesNeeded(diagrams, 1.25, fresh()), [
      { name: "t.svg", copy: "t@125.svg" },
      { name: "t_001.svg", copy: "t_001@125.svg" },
    ]);
  });

  test("at or below 100 % no diagram needs a copy — the original file downscales into the box", () => {
    // The threshold is decided here, in the logic module: a null factor (Fit) is asked for like
    // any other, and the glue guards nothing.
    for (const factor of [0.25, 0.5, 0.75, 1, null]) {
      assert.deepEqual(copiesNeeded([{ name: "t.svg", width: 118, height: 131 }], factor, fresh()), [], `factor ${factor}`);
    }
  });

  test("a diagram without a known size needs none — the glue shows it unsized", () => {
    const unsized = { name: "t.svg", width: null, height: null }; // a header that states no size and no viewBox
    assert.deepEqual(copiesNeeded([unsized, { name: "t_001.svg", width: 640, height: 480 }], 1.25, fresh()), [
      { name: "t_001.svg", copy: "t_001@125.svg" },
    ]);
  });

  test("a diagram the record marks unscalable needs none — it is shown unsized past 100 %", () => {
    const record = fresh();
    record.unscalable.add("t.svg");
    assert.deepEqual(copiesNeeded([{ name: "t.svg", width: 118, height: 131 }], 1.25, record), []);
  });

  test("a diagram whose copy the record holds needs none — the second visit to a step writes nothing", () => {
    const record = fresh();
    record.written.add("t@125.svg"); // written on the first visit to 125 %
    const diagrams = [{ name: "t.svg", width: 118, height: 131 }, { name: "t_001.svg", width: 640, height: 480 }];
    assert.deepEqual(copiesNeeded(diagrams, 1.25, record), [{ name: "t_001.svg", copy: "t_001@125.svg" }]);
    // At another step the same diagram needs that step's copy.
    assert.deepEqual(copiesNeeded(diagrams, 1.5, record), [
      { name: "t.svg", copy: "t@150.svg" }, { name: "t_001.svg", copy: "t_001@150.svg" },
    ]);
  });

  test("a diagram whose name gives no copy needs none — there is no file to show it from", () => {
    // Not reachable from the glue today (the render keeps .svg names); the rule holds anyway.
    const diagrams = [{ name: "t.png", width: 118, height: 131 }, { name: "t.svg", width: 640, height: 480 }];
    assert.deepEqual(copiesNeeded(diagrams, 1.25, fresh()), [{ name: "t.svg", copy: "t@125.svg" }]);
  });

  test("an empty list, or diagrams that are not a list, needs nothing", () => {
    assert.deepEqual(copiesNeeded([], 1.25, fresh()), []);
    for (const notAList of [undefined, null, "t.svg", 7]) {
      assert.deepEqual(copiesNeeded(notAList, 1.25, fresh()), [], String(notAList));
    }
  });

  test("a factor that is not a positive finite number needs no copy of anything", () => {
    for (const bad of [0, -1, NaN, Infinity, undefined, null, "1.25"]) {
      assert.deepEqual(copiesNeeded([{ name: "t.svg", width: 118, height: 131 }], bad, fresh()), [], `factor ${bad}`);
    }
  });
});

describe("shownPicture", () => {
  // One folder's record before a copy was written into it, and a diagram of a known size.
  const fresh = () => ({ written: new Set(), unscalable: new Set() });
  const diagram = { name: "t.svg", width: 118, height: 131 };

  test("at or below 100 % the original file is shown, sized by the factor", () => {
    assert.deepEqual(shownPicture(diagram, 1, fresh()), { file: "t.svg", size: { width: 118, height: 131 } });
    assert.deepEqual(shownPicture(diagram, 0.5, fresh()), { file: "t.svg", size: { width: 59, height: 65.5 } });
  });

  test("past 100 % the rescaled copy is shown, sized by the factor — the picture grows", () => {
    assert.deepEqual(shownPicture(diagram, 1.25, fresh()), { file: "t@125.svg", size: { width: 147.5, height: 163.75 } });
    assert.deepEqual(shownPicture(diagram, 2, fresh()), { file: "t@200.svg", size: { width: 236, height: 262 } });
  });

  test("past 100 % a diagram without a known size is shown from its original file, unsized", () => {
    const unsized = { name: "t.svg", width: null, height: null }; // a header that states no size and no viewBox
    assert.deepEqual(shownPicture(unsized, 1.25, fresh()), { file: "t.svg", size: null });
  });

  test("past 100 % a diagram the record marks unscalable is shown from its original file, unsized", () => {
    // The header could not be restated, so no copy exists: never the unscaled picture in a grown box.
    const record = fresh();
    record.unscalable.add("t.svg");
    assert.deepEqual(shownPicture(diagram, 1.25, record), { file: "t.svg", size: null });
  });

  test("past 100 % a diagram whose name gives no copy is shown from its original file, unsized", () => {
    // Not reachable from the glue today (a render keeps .svg names); were it reached, a sized box
    // around the unscaled original would be the very bug the copies exist to fix.
    const png = { name: "t.png", width: 118, height: 131 };
    assert.deepEqual(shownPicture(png, 1.25, fresh()), { file: "t.png", size: null });
  });

  test("at or below 100 % the record's unscalable mark changes nothing — the original still downsizes into the box", () => {
    // The mark is for a zoom past 100 % alone: at or below it nothing is written and no copy is needed.
    const record = fresh();
    record.unscalable.add("t.svg");
    assert.deepEqual(shownPicture(diagram, 0.75, record), { file: "t.svg", size: { width: 88.5, height: 98.25 } });
    assert.deepEqual(shownPicture(diagram, 1, record), { file: "t.svg", size: { width: 118, height: 131 } });
  });
});

describe("afterEnsure", () => {
  // What a render sees when its ensure comes back: whether the preview is still live, whether
  // every copy is in the folder, the factor it ensured, and the factor in force now.
  const after = (fields) => afterEnsure({ live: true, written: true, ensured: 1.5, now: 1.5, ...fields });

  test("live, every copy written, the factor unmoved: the folder is shown", () => {
    assert.equal(after({}), "show");
  });

  test("the preview no longer live: the render leaves — and a failed write is not told apart from a finished one", () => {
    // Source was pressed while the ensure awaited: the zoom state must not be touched, so the next
    // Preview of the file inherits the factor. The write's fate is beside the point.
    assert.equal(after({ live: false }), "leave");
    assert.equal(after({ live: false, written: false }), "leave");
    assert.equal(after({ live: false, now: 2 }), "leave");
  });

  test("the factor moved while the ensure awaited (a click): the factor now in force is ensured, not this one shown", () => {
    // The folder has the copies of 150 %, but 200 % is in force now: shown as it is, it would point
    // at a file that is not there.
    assert.equal(after({ now: 2 }), "again");
    assert.equal(after({ now: 1.25 }), "again");
    // Fit during the ensure is the same rule: the next pass finds nothing to ensure and shows at Fit.
    assert.equal(after({ now: null }), "again");
  });

  test("a failed write with the factor unmoved: the zoom falls back to Fit — never a folder shown without its copies", () => {
    assert.equal(after({ written: false }), "fit");
  });

  test("a failed write and a moved factor: the factor now in force is ensured first — Fit only if that fails too", () => {
    // The person's last click is honoured when its copies can be written; a failure that persists
    // meets an unmoved factor on the next pass and ends in Fit all the same.
    assert.equal(after({ written: false, now: 2 }), "again");
  });
});

describe("afterZoomClick", () => {
  // What a click's task sees when its write returned: whether the preview is still live, whether
  // its click is still the latest (no newer click, no Fit), whether the folder it wrote into is
  // still the one on show, and whether every copy it needs is in the folder. Three answers come
  // back, and the glue reads each on its own.
  const after = (fields) => afterZoomClick({ live: true, current: true, sameRender: true, written: true, ...fields });

  test("live, still the latest click, the same folder on show, every copy written: the factor moves", () => {
    assert.deepEqual(after({}), { move: true, release: false, takeBack: false });
  });

  test("a newer click or Fit came: nothing happens — the target belongs to the newer click", () => {
    // The last click wins, a Fit included: this click's factor is not put back over it, and the
    // factor the newer click asked for is not released by an older task's return.
    const nothing = { move: false, release: false, takeBack: false };
    assert.deepEqual(after({ current: false }), nothing);
    assert.deepEqual(after({ current: false, written: false }), nothing);
  });

  test("the preview is no longer live: nothing is touched and nothing is taken back, whatever became of the write", () => {
    // Source was pressed while the write awaited: the factor stays for the next Preview to inherit
    // (never Fit), and a preview that is merely not live deletes nothing — dropping a folder is
    // never a dead task's to do.
    const nothing = { move: false, release: false, takeBack: false };
    assert.deepEqual(after({ live: false }), nothing);
    assert.deepEqual(after({ live: false, written: false }), nothing);
    assert.deepEqual(after({ live: false, sameRender: false }), nothing);
  });

  test("the write failed: the factor stays where it was — never Fit — and the target is released", () => {
    // A failed write is told apart from an abandoned one (above) where it matters: nothing here
    // turns the zoom to Fit, and the next click steps from the factor in force, not from a target
    // nobody will reach.
    const failed = after({ written: false });
    assert.equal(failed.move, false);
    assert.equal(failed.release, true);
  });

  test("the folder was swapped under the write: the factor stays and the target is released", () => {
    // The click is given up for good: the folder its copies went into is on its way out, and the
    // next click is the new folder's own — it steps from the factor in force.
    const swapped = after({ sameRender: false });
    assert.equal(swapped.move, false);
    assert.equal(swapped.release, true);
  });

  test("the folder was swapped under the write: the copies that landed in it are taken back", () => {
    // The old folder of a live preview is on its way out, and a copy landing in it under the drop
    // would keep the folder on disk until the ten-minute sweep: the task that wrote it removes it.
    // What became of the rest of the write does not matter: what landed is taken back all the same.
    assert.equal(after({ sameRender: false }).takeBack, true);
    assert.equal(after({ sameRender: false, written: false }).takeBack, true);
  });

  test("a newer click on top of a swapped folder: the target is the newer click's, the copies are still taken back", () => {
    // Two rules cross here and neither eats the other: the target is not released (the newer click
    // steps from it), and the older task still cleans up after itself.
    assert.deepEqual(after({ current: false, sameRender: false }), { move: false, release: false, takeBack: true });
  });

  test("nothing is taken back from the folder on show: a failed write's landed copies stay", () => {
    // The next click finds them and writes only the rest.
    assert.equal(after({ written: false }).takeBack, false);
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
