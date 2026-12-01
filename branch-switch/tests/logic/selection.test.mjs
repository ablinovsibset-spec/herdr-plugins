// moveSelection / clampSelection: where ↑ and ↓ take the highlighted row of the branch list.
import { test, describe } from "node:test";
import assert from "node:assert/strict";
import { moveSelection, clampSelection } from "../../mods/branches/logic.js";

describe("moveSelection", () => {
  test("down and up move one row", () => {
    assert.equal(moveSelection(1, 1, 5), 2);
    assert.equal(moveSelection(1, -1, 5), 0);
  });

  test("the list wraps around at both ends", () => {
    assert.equal(moveSelection(4, 1, 5), 0);
    assert.equal(moveSelection(0, -1, 5), 4);
  });

  test("a list of one row stays on it", () => {
    assert.equal(moveSelection(0, 1, 1), 0);
    assert.equal(moveSelection(0, -1, 1), 0);
  });

  test("an empty list has nothing to move to: 0, never NaN (what `x % 0` gives)", () => {
    assert.equal(moveSelection(0, 1, 0), 0);
    assert.equal(moveSelection(3, -1, 0), 0);
    assert.equal(moveSelection(0, 1, undefined), 0);
  });

  test("a stale index outside the list still lands inside it", () => {
    assert.equal(moveSelection(7, 1, 5), 3);
    assert.equal(moveSelection(7, -1, 5), 1);
  });
});

describe("clampSelection", () => {
  test("an index inside the list is kept", () => {
    assert.equal(clampSelection(0, 5), 0);
    assert.equal(clampSelection(4, 5), 4);
  });

  test("a filter that shortened the list pulls the index back onto its last row", () => {
    assert.equal(clampSelection(7, 3), 2);
    assert.equal(clampSelection(4, 1), 0);
  });

  test("a negative index (nothing chosen yet) becomes the first row", () => {
    assert.equal(clampSelection(-1, 5), 0);
  });

  test("an empty list gives 0, which the view reads as nothing selected", () => {
    assert.equal(clampSelection(4, 0), 0);
    assert.equal(clampSelection(2, undefined), 0);
  });
});
