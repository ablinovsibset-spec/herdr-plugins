// The render-folder decisions the glue module consults: how a render folder is named (by its
// creation time, so a sweep can tell a folder's age from the name alone), when a folder is stale,
// the order of the diagrams the engine wrote into a folder, and the natural size of an SVG header.
import { test, describe } from "node:test";
import assert from "node:assert/strict";
import {
  RENDER_TTL_MS, RENDER_TIMEOUT_MS, RENDER_TIMEOUT_MESSAGE,
  renderFolderName, renderFolderAgeMs, isStaleRenderFolder, renderFolderToDrop,
  diagramOrder, svgNaturalSize, renderErrorMessage,
} from "../../mods/my-files/plantuml-preview-logic.js";

describe("the render timeout", () => {
  test("ten seconds, and the message names them", () => {
    // The spec: "a render that takes longer than 10 seconds to stop with a message". Both are
    // pinned here by their literals — the message is built from the constant, so they cannot
    // drift apart — and the README quotes the message verbatim.
    assert.equal(RENDER_TIMEOUT_MS, 10000);
    assert.equal(RENDER_TIMEOUT_MESSAGE, "The diagram took longer than 10 seconds to render and was stopped.");
  });
});

describe("renderFolderName", () => {
  test("starts with the time it was created, and the age comes back from the name", () => {
    const now = Date.UTC(2026, 11, 18, 10, 30, 0, 123);
    const name = renderFolderName(now);
    assert.match(name, /^2026-12-18/); // the creation time leads the name
    // The name must not carry characters that make shells or globs awkward.
    assert.doesNotMatch(name, /[:. ]/);
    // The name alone tells the age: zero elapsed, zero age.
    assert.equal(renderFolderAgeMs(name, now), 0);
    // Five minutes later the same name reports the elapsed time.
    assert.equal(renderFolderAgeMs(name, now + 5 * 60 * 1000), 5 * 60 * 1000);
  });

  test("names made a moment apart differ, so two copies do not collide", () => {
    const a = renderFolderName(Date.UTC(2026, 11, 18, 10, 30, 0, 123));
    const b = renderFolderName(Date.UTC(2026, 11, 18, 10, 30, 0, 124));
    assert.notEqual(a, b);
  });

  test("names sort chronologically as strings", () => {
    const early = renderFolderName(Date.UTC(2026, 0, 5, 8, 0, 0, 0));
    const late = renderFolderName(Date.UTC(2026, 11, 18, 10, 30, 0, 123));
    assert.ok(early < late, `expected ${early} to sort before ${late}`);
  });
});

describe("isStaleRenderFolder", () => {
  const now = Date.UTC(2026, 11, 18, 10, 30, 0, 0);

  test("the ten-minute policy: fresh folders stay, older ones go", () => {
    assert.equal(RENDER_TTL_MS, 10 * 60 * 1000);
    const fresh = renderFolderName(now - 9 * 60 * 1000);
    assert.equal(isStaleRenderFolder(fresh, now), false);
    const justUnder = renderFolderName(now - 10 * 60 * 1000);
    assert.equal(isStaleRenderFolder(justUnder, now), false); // exactly ten minutes is not older
    const stale = renderFolderName(now - 10 * 60 * 1000 - 1);
    assert.equal(isStaleRenderFolder(stale, now), true);
    const ancient = renderFolderName(now - 60 * 60 * 1000);
    assert.equal(isStaleRenderFolder(ancient, now), true);
  });

  test("a folder whose name is not a render folder is never reported stale", () => {
    // The sweep deletes only what it understands; a hand-made or oddly named folder stays.
    for (const name of [".gitkeep", "notes", "2026-12-18", ""]) {
      assert.equal(isStaleRenderFolder(name, now), false, name);
      assert.equal(renderFolderAgeMs(name, now), null, name);
    }
    // A well-formed name dated in the future parses (age clamps to 0) and is never stale, so the
    // sweep cannot mistake it for garbage and delete it.
    const future = "9999-12-31T00-00-00-000Z";
    assert.equal(renderFolderAgeMs(future, now), 0);
    assert.equal(isStaleRenderFolder(future, now), false);
  });

  test("the ten minutes protect a sibling copy's fresh render from a first-render sweep", () => {
    // Copy A sweeps folders older than ten minutes at its first render; copy B's folder, made two
    // minutes ago, is fresh by NAME and must not look stale to A.
    const bFolder = renderFolderName(now - 2 * 60 * 1000);
    assert.equal(isStaleRenderFolder(bFolder, now), false);
  });
});

describe("renderFolderToDrop", () => {
  // Two render folders of one view copy: the previous one, on show until now, and the current one,
  // the folder a render just wrote into (a later name — the name is the creation time).
  const previous = renderFolderName(Date.UTC(2026, 11, 18, 10, 30, 0, 123));
  const current = renderFolderName(Date.UTC(2026, 11, 18, 10, 30, 1, 0));

  test("a render whose picture is now on show deletes the previous one, never its own", () => {
    // The old picture goes exactly when the new one is there: nothing in between is deleted.
    assert.equal(renderFolderToDrop(current, previous, true), previous);
  });

  test("the first picture of a copy replaces nothing", () => {
    assert.equal(renderFolderToDrop(current, null, true), null);
  });

  test("a failed render deletes its own folder; the previous picture's folder is kept", () => {
    // PlantUML writes an error image into the folder of a failed render: with live refresh, every
    // save of a broken diagram would leave one more behind. It goes at once; the previous folder
    // stays until a later successful render replaces it.
    assert.equal(renderFolderToDrop(current, previous, false), current);
    assert.equal(renderFolderToDrop(current, null, false), current);
  });

  test("a render that failed before it got a folder deletes nothing", () => {
    // No engine, a vanished file, a remote machine, a failed sweep: nothing was written.
    assert.equal(renderFolderToDrop(null, previous, false), null);
    assert.equal(renderFolderToDrop(null, null, false), null);
  });

  test("the folder on show is never the one deleted", () => {
    // Two renders of one copy within the same millisecond share a name: dropping "the previous
    // one" would then delete the picture just shown.
    assert.equal(renderFolderToDrop(current, current, true), null);
  });
});

describe("diagramOrder", () => {
  test("the unsuffixed diagram first, then the numeric suffixes by value, not alphabetically", () => {
    // Alphabetical order would put seq_10.svg before seq_9.svg; file order must not.
    const ordered = diagramOrder(["seq_002.svg", "seq_10.svg", "seq.svg", "seq_001.svg", "seq_9.svg"]);
    assert.deepEqual(ordered, ["seq.svg", "seq_001.svg", "seq_002.svg", "seq_9.svg", "seq_10.svg"]);
  });

  test("a single-diagram render is just the one file", () => {
    assert.deepEqual(diagramOrder(["activity.svg"]), ["activity.svg"]);
  });

  test("names that are not diagram files go last, alphabetical, and the input is not changed", () => {
    const names = ["notes.txt", "b.svg", "a.puml", "a_001.svg"];
    const ordered = diagramOrder(names);
    assert.deepEqual(ordered, ["b.svg", "a_001.svg", "a.puml", "notes.txt"]);
    assert.deepEqual(names, ["notes.txt", "b.svg", "a.puml", "a_001.svg"]); // the input is untouched
  });

  test("the engine's multi-diagram naming for a whole document, in document order", () => {
    // What the engine wrote for a three-diagram file called flow.puml, arriving from readdir.
    const ordered = diagramOrder(["flow_002.svg", "flow.svg", "flow_001.svg"]);
    assert.deepEqual(ordered, ["flow.svg", "flow_001.svg", "flow_002.svg"]);
  });
});

describe("renderErrorMessage", () => {
  test("the engine's syntax error: line number and message kept", () => {
    // The shape the research notes recorded: exit 200, stderr `ERROR 1 <message>` and
    // `Error line N in standard input`.
    const stderr = "ERROR 1 Syntax error in diagram block\nError line 12 in standard input\n";
    const message = renderErrorMessage(200, stderr);
    assert.match(message, /\bline 12\b/);
    assert.match(message, /Syntax error in diagram block/);
  });

  test("control characters are stripped and the message is one line", () => {
    const stderr = "ERROR 1\tUnexpected value\r\nError line 3 in standard input\n";
    const message = renderErrorMessage(200, stderr);
    assert.doesNotMatch(message, /[\r\n\t]/);
    assert.ok(!message.includes("\n"));
  });

  test("a long message is capped", () => {
    const long = "x".repeat(2000);
    const message = renderErrorMessage(200, `ERROR 1 ${long}\nError line 1 in standard input`);
    assert.ok(message.length <= 301, `expected the message capped, got ${message.length}`);
  });

  test("the engine's trailing line fragment is not duplicated into the message", () => {
    const message = renderErrorMessage(200, "ERROR 1 Syntax error in diagram block\nError line 12 in standard input\n");
    assert.doesNotMatch(message, /Error line/); // the line is reported once, as "on line 12"
    assert.match(message, /on line 12/);
  });

  test("without a parsable line or message: the exit code and stderr are named", () => {
    assert.match(renderErrorMessage(1, "cannot open file"), /code 1/);
    assert.match(renderErrorMessage(1, "cannot open file"), /cannot open file/);
    assert.match(renderErrorMessage(9, ""), /code 9/);
    assert.match(renderErrorMessage(9, undefined), /code 9/);
  });
});

describe("svgNaturalSize", () => {
  test("px, pt and bare numbers in the header attributes", () => {
    assert.deepEqual(
      svgNaturalSize('<svg xmlns="http://www.w3.org/2000/svg" version="1.1" width="417px" height="169px"><g/></svg>'),
      { width: 417, height: 169 },
    );
    assert.deepEqual(
      svgNaturalSize('<svg width="300pt" height="200pt" viewBox="0 0 300 200"></svg>'),
      { width: 300, height: 200 }, // the header's own numbers, the unit ignored
    );
    assert.deepEqual(svgNaturalSize('<svg width="120" height="80"></svg>'), { width: 120, height: 80 });
  });

  test("a header without sizes falls back to the viewBox", () => {
    assert.deepEqual(
      svgNaturalSize('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 640 480"></svg>'),
      { width: 640, height: 480 },
    );
    assert.deepEqual(
      svgNaturalSize('<svg viewBox="10.5 20.25 512.5 384.25"></svg>'),
      { width: 512.5, height: 384.25 },
    );
  });

  test("a header without any size statement yields null (the image is left unsized = natural)", () => {
    assert.equal(svgNaturalSize('<svg xmlns="http://www.w3.org/2000/svg"><g/></svg>'), null);
    // Width without height is no size at all.
    assert.equal(svgNaturalSize('<svg width="100"></svg>'), null);
  });

  test("multi-line headers and non-SVG input", () => {
    assert.deepEqual(
      svgNaturalSize('<svg\n  xmlns="http://www.w3.org/2000/svg"\n  width="42px"\n  height="17px"\n>'),
      { width: 42, height: 17 },
    );
    assert.equal(svgNaturalSize(""), null);
    assert.equal(svgNaturalSize("not an svg at all"), null);
    assert.equal(svgNaturalSize(null), null);
    assert.equal(svgNaturalSize(undefined), null);
  });
});
