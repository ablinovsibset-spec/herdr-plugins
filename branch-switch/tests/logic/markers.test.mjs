// syncMarker, dirtyMarker, rowMarker: the `*` and `↑N ↓M` texts next to a branch name.
import { test, describe } from "node:test";
import assert from "node:assert/strict";
import { syncMarker, dirtyMarker, rowMarker, parseBranches } from "../../mods/branches/logic.js";
import { local, remote, FOR_EACH_REF_OUTPUT } from "./fixtures.mjs";

describe("syncMarker", () => {
  test("ahead and behind", () => {
    assert.equal(syncMarker({ ahead: 2, behind: 1 }), "↑2 ↓1");
  });

  test("only ahead, or only behind", () => {
    assert.equal(syncMarker({ ahead: 2, behind: 0 }), "↑2");
    assert.equal(syncMarker({ ahead: 0, behind: 3 }), "↓3");
  });

  test("in sync with its upstream: nothing", () => {
    assert.equal(syncMarker({ ahead: 0, behind: 0 }), "");
  });

  test("no upstream, or counts that make no sense: nothing", () => {
    assert.equal(syncMarker(null), "");
    assert.equal(syncMarker(undefined), "");
    assert.equal(syncMarker({ ahead: -1, behind: 0 }), "");
  });

  test("takes a parsed row as it is", () => {
    assert.equal(syncMarker(local("main", 1, { behind: 4 })), "↓4");
    assert.equal(syncMarker(local("main", 1, { gone: true })), "");
  });
});

describe("dirtyMarker", () => {
  test("* from the first uncommitted change on, nothing on a clean tree", () => {
    assert.equal(dirtyMarker(0), "");
    assert.equal(dirtyMarker(1), "*");
    assert.equal(dirtyMarker(300), "*");
    assert.equal(dirtyMarker(undefined), "");
  });
});

describe("rowMarker", () => {
  test("a local branch: its own ahead/behind against its upstream", () => {
    assert.equal(rowMarker(local("main", 1, { ahead: 1, behind: 2 })), "↑1 ↓2");
    assert.equal(rowMarker(local("main", 1, { ahead: 1 })), "↑1");
    assert.equal(rowMarker(local("main", 1)), "");
    assert.equal(rowMarker(local("main", 1, { gone: true })), "");
  });

  test("a remote row never has a marker", () => {
    assert.equal(rowMarker(remote("origin", "main", 1)), "");
    assert.equal(rowMarker({ ...remote("origin", "main", 1), ahead: 1, behind: 1 }), "");
  });

  test("the markers of a real capture, row by row", () => {
    const rows = parseBranches(FOR_EACH_REF_OUTPUT);
    assert.deepEqual(rows.map(rowMarker), ["↑1", "↓1", "↑1 ↓1", "", "", "", "", "", "", "", "", "", "", ""]);
  });
});
