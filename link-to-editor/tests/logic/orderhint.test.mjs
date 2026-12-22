// The handler-order hint (user story 11): when the shown layout's link_handlers puts another
// mod ahead of link-to-editor, the handler shows a hint once per app run and the installer prints
// the same sentence at the end of install — orderHint() is the single place the wording lives, so
// the two never drift. The wording is pinned once for both suites, in tests/fixtures/order-hint.tsv
// (ticket #35): every case here asserts orderHint()'s return against the fixture's sentence, and
// the installer suite asserts the installer prints that same sentence. The fixture's tab format
// cannot carry the non-array inputs or the empty array, so those stay inline below.
// namesAhead() is the slice underneath — the names ahead of a mod — and is pinned here too:
// link.js's self-check probes exactly those names, and the installer's bash mirror computes the
// same slice (the shared fixture pins the sentence both print).
import { test, describe } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { namesAhead, orderHint } from "../../mods/link-to-editor/logic.js";

const MOD = "link-to-editor";
const FIXTURE = new URL("../fixtures/order-hint.tsv", import.meta.url);

// The fixture's cases: { names, sentence } — sentence "-" means null.
function* fixtureCases() {
  for (const line of readFileSync(FIXTURE, "utf8").split("\n")) {
    if (line === "" || line.startsWith("#")) continue;
    const fields = line.split("\t");
    const sentence = fields[fields.length - 1];
    yield { names: fields.slice(0, -1), sentence: sentence === "-" ? null : sentence };
  }
}

describe("orderHint", () => {
  // The array cases, as the fixture pins them — including the installer's case, where
  // link-to-editor is not in the array yet and every entry counts as ahead of it.
  for (const { names, sentence } of fixtureCases()) {
    const label = `[${names.map((n) => JSON.stringify(n)).join(", ")}] → ${sentence ? "the fixture's sentence" : "null"}`;
    test(label, () => {
      assert.equal(orderHint(names, MOD), sentence);
    });
  }

  test("null without an array — a layout without link_handlers, or none shown", () => {
    assert.equal(orderHint(null, MOD), null);
    assert.equal(orderHint(undefined, MOD), null);
    assert.equal(orderHint("editor-links", MOD), null);
  });

  test("null for an empty array — the fixture's tab format cannot carry it", () => {
    assert.equal(orderHint([], MOD), null);
  });
});

describe("namesAhead", () => {
  test("the names before the mod, in layout order", () => {
    assert.deepEqual(namesAhead(["editor-links", "link-to-editor", "terminal-links"], MOD),
      ["editor-links"]);
  });

  test("a mod not in the array counts everything as ahead — the installer's case", () => {
    assert.deepEqual(namesAhead(["editor-links", "terminal-links"], MOD),
      ["editor-links", "terminal-links"]);
  });

  test("nothing is ahead when the mod stands first", () => {
    assert.deepEqual(namesAhead([MOD, "editor-links"], MOD), []);
  });

  test("a second entry spelling the mod never counts as ahead", () => {
    assert.deepEqual(namesAhead([MOD, "editor-links", MOD], MOD), []);
    assert.deepEqual(namesAhead(["editor-links", MOD, MOD], MOD), ["editor-links"]);
  });

  test("an empty array, a non-array or nothing has nothing ahead", () => {
    assert.deepEqual(namesAhead([], MOD), []);
    assert.deepEqual(namesAhead(null, MOD), []);
    assert.deepEqual(namesAhead(undefined, MOD), []);
    assert.deepEqual(namesAhead("editor-links", MOD), []);
  });
});
