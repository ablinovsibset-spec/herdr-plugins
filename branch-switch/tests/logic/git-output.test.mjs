// parseHead, parseAheadBehind, parseChangedCount: the status-bar branch label's git output.
import { test, describe } from "node:test";
import assert from "node:assert/strict";
import { parseHead, parseAheadBehind, parseChangedCount } from "../../mods/branches/logic.js";

describe("parseHead", () => {
  test("on a branch: its name, without refs/heads/", () => {
    assert.deepEqual(parseHead({ symbolicRef: "refs/heads/main\n", revParse: "e147257\n" }), { name: "main" });
  });

  test("a branch name keeps its slashes", () => {
    assert.deepEqual(parseHead({ symbolicRef: "refs/heads/feature/login\n", revParse: "e147257\n" }), { name: "feature/login" });
  });

  test("detached HEAD (symbolic-ref prints nothing): the short SHA", () => {
    assert.deepEqual(parseHead({ symbolicRef: "", revParse: "e147257\n" }), { detached: true, short: "e147257" });
  });

  test("not a git repository (both print nothing): null, the label hides", () => {
    assert.equal(parseHead({ symbolicRef: "", revParse: "" }), null);
    assert.equal(parseHead({}), null);
    assert.equal(parseHead({ symbolicRef: null, revParse: undefined }), null);
  });

  test("a longer abbreviation is kept as git printed it", () => {
    assert.deepEqual(parseHead({ symbolicRef: "", revParse: "0123456789abcdef\n" }), {
      detached: true,
      short: "0123456789abcdef",
    });
  });

  test("text that is not a hex SHA on a failed symbolic-ref is not taken for one", () => {
    assert.equal(parseHead({ symbolicRef: "", revParse: "fatal: not a git repository\n" }), null);
  });
});

describe("parseAheadBehind", () => {
  test("left is ahead, right is behind (rev-list --left-right --count HEAD...@{upstream})", () => {
    assert.deepEqual(parseAheadBehind("1\t2\n"), { ahead: 1, behind: 2 });
  });

  test("zero counters on either side", () => {
    assert.deepEqual(parseAheadBehind("1\t0\n"), { ahead: 1, behind: 0 });
    assert.deepEqual(parseAheadBehind("0\t1\n"), { ahead: 0, behind: 1 });
    assert.deepEqual(parseAheadBehind("0\t0\n"), { ahead: 0, behind: 0 });
  });

  test("no upstream (the command fails and prints nothing): null", () => {
    assert.equal(parseAheadBehind(""), null);
    assert.equal(parseAheadBehind(null), null);
    assert.equal(parseAheadBehind(undefined), null);
  });

  test("anything but two numbers is null", () => {
    assert.equal(parseAheadBehind("fatal: no upstream configured for branch 'plain'\n"), null);
    assert.equal(parseAheadBehind("1\n"), null);
    assert.equal(parseAheadBehind("1\t2\t3\n"), null);
    assert.equal(parseAheadBehind("-1\t2\n"), null);
  });

  test("large counts stay exact", () => {
    assert.deepEqual(parseAheadBehind("123456\t789012\n"), { ahead: 123456, behind: 789012 });
  });
});

describe("parseChangedCount", () => {
  test("one line per change in status --porcelain output", () => {
    assert.equal(parseChangedCount(" M f\n?? u\n"), 2);
  });

  test("a clean tree: 0", () => {
    assert.equal(parseChangedCount(""), 0);
    assert.equal(parseChangedCount(null), 0);
  });

  test("a last line without a newline still counts", () => {
    assert.equal(parseChangedCount("M  staged\nMM both"), 2);
  });

  test("renames and quoted paths stay one line each", () => {
    assert.equal(parseChangedCount('R  old -> new\n?? "spa\\303\\251"\nAM a\n'), 3);
  });

  test("CRLF line endings are tolerated", () => {
    assert.equal(parseChangedCount(" M f\r\n?? u\r\n"), 2);
  });
});
