// listHeight: the height of the branches popup's list. The popup's surface is as tall as its
// content (no size is promised to a `popup`, and on 0.1.18 the declared height does not stretch
// it), so the view gives the list an explicit height: its rows and group headers, capped — a
// long list scrolls instead of growing the popup over the screen — and an empty list is one
// placeholder line tall.
import { test, describe } from "node:test";
import assert from "node:assert/strict";
import {
  listHeight,
  ROW_HEIGHT,
  HEADER_HEIGHT,
  EMPTY_HEIGHT,
  LIST_CHROME,
  LIST_CAP,
  POPUP,
  groupBranches,
} from "../../mods/branches/logic.js";
import { local, remote } from "./fixtures.mjs";

describe("the height constants", () => {
  test("LIST_CAP keeps the whole popup near POPUP.height: POPUP.height minus the chrome", () => {
    assert.equal(POPUP.height - LIST_CAP, LIST_CHROME);
    assert.ok(LIST_CAP > 0 && LIST_CAP < POPUP.height);
  });
});

describe("listHeight", () => {
  const rows = [local("main", 1700000000), local("feature/x", 1700000001), remote("origin", "main", 1700000000)];

  test("a short list is exactly its rows and group headers tall", () => {
    assert.equal(ROW_HEIGHT, 28);
    assert.equal(HEADER_HEIGHT, 24);
    assert.equal(listHeight(rows), 3 * 28 + 2 * 24);
  });

  test("an empty list (loading, nothing found, no repository) is its one placeholder line tall", () => {
    assert.equal(EMPTY_HEIGHT, 30);
    assert.equal(listHeight([]), EMPTY_HEIGHT);
  });

  test("a long list stops at the cap: it scrolls instead of growing the popup", () => {
    const many = Array.from({ length: 50 }, (_, i) => local(`b${i}`, 1700000000 + i));
    assert.equal(listHeight(many), LIST_CAP);
    assert.ok(LIST_CAP < 50 * ROW_HEIGHT);
  });

  test("the current branch's section draws no header — its mark is on the row", () => {
    const ordered = [local("main", 1700000000, { current: true }), local("dev", 1700000000), remote("origin", "main", 1700000000)];
    assert.equal(groupBranches(ordered).length, 3);
    assert.equal(listHeight(ordered), 3 * 28 + 2 * 24);
  });
});
