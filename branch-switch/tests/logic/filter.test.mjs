// filterBranches: the case-insensitive substring filter of the branch list.
import { test, describe } from "node:test";
import assert from "node:assert/strict";
import { orderBranches, filterBranches, groupBranches } from "../../mods/branches/logic.js";
import { local, remote, seeded, isSubsequence } from "./fixtures.mjs";

const names = (rows) => rows.map((row) => row.name);
const ROWS = [
  local("develop", 700),
  local("Feature/login", 900),
  local("main", 500),
  remote("origin", "main", 1),
  remote("origin", "feature/x", 1),
  remote("upstream", "main", 1),
];
const LIST = orderBranches(ROWS, "develop"); // develop, Feature/login, main, origin/feature/x, origin/main, upstream/main

describe("filterBranches", () => {
  test("a substring of the name, whatever the case on either side", () => {
    assert.deepEqual(names(filterBranches(LIST, "FEAT")), ["Feature/login", "origin/feature/x"]);
    assert.deepEqual(names(filterBranches(LIST, "feature/X")), ["origin/feature/x"]);
  });

  test("matches inside the name, not only at its start", () => {
    assert.deepEqual(names(filterBranches(LIST, "login")), ["Feature/login"]);
  });

  test("applies to every group of the list", () => {
    assert.deepEqual(names(filterBranches(LIST, "main")), ["main", "origin/main", "upstream/main"]);
  });

  test("the current branch stays first and flagged when it matches", () => {
    const filtered = filterBranches(LIST, "ELO");
    assert.deepEqual(names(filtered), ["develop"]);
    assert.equal(filtered[0].current, true);
    assert.deepEqual(names(filterBranches(LIST, "e")), ["develop", "Feature/login", "origin/feature/x", "upstream/main"]);
  });

  test("the current branch is simply gone when it does not match", () => {
    const filtered = filterBranches(LIST, "origin");
    assert.deepEqual(names(filtered), ["origin/feature/x", "origin/main"]);
    assert.equal(filtered.some((row) => row.current), false);
  });

  test("a group left empty is not in the sections", () => {
    const sections = groupBranches(filterBranches(LIST, "origin"));
    assert.deepEqual(sections.map((section) => section.remote), ["origin"]);
    assert.deepEqual(sections[0].rows.map((row) => row.name), ["origin/feature/x", "origin/main"]);
  });

  test("an empty, blank or missing query keeps everything in order", () => {
    for (const query of ["", "   ", null, undefined]) {
      assert.deepEqual(names(filterBranches(LIST, query)), names(LIST), String(query));
    }
  });

  test("a query matching nothing gives an empty list", () => {
    assert.deepEqual(filterBranches(LIST, "nope"), []);
    assert.deepEqual(filterBranches([], "main"), []);
  });

  test("surrounding whitespace in the query is ignored", () => {
    assert.deepEqual(names(filterBranches(LIST, "  main \t")), ["main", "origin/main", "upstream/main"]);
  });

  test("the input list is left as it was and the result is another array", () => {
    const before = JSON.stringify(LIST);
    const filtered = filterBranches(LIST, "");
    assert.notEqual(filtered, LIST);
    assert.equal(JSON.stringify(LIST), before);
  });

  test("filtering never reorders: the result is the input in the same relative order", () => {
    const random = seeded(11);
    for (let round = 0; round < 50; round += 1) {
      // A short piece of some row's name: a query that matches at least that row.
      const name = LIST[Math.floor(random() * LIST.length)].name.toLowerCase();
      const start = Math.floor(random() * name.length);
      const query = name.slice(start, start + 1 + Math.floor(random() * 3));
      const filtered = filterBranches(LIST, query);
      assert.ok(filtered.length > 0, `query "${query}"`);
      assert.ok(isSubsequence(filtered, LIST), `query "${query}"`);
    }
  });
});
