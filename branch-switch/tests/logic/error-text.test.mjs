// clipError: what of git's stderr the branches list shows under its rows (red, one paragraph).
// isNotRepository: git's own "this is not a repository", told apart from any other failure.
import { test, describe } from "node:test";
import assert from "node:assert/strict";
import { clipError, isNotRepository } from "../../mods/branches/logic.js";

/** What `git switch` prints on stderr when a dirty tree is in the way (captured from git). */
const DIRTY = [
  "error: Your local changes to the following files would be overwritten by checkout:",
  "\tf.txt",
  "Please commit your changes or stash them before you switch branches.",
  "Aborting",
  "",
].join("\n");

describe("clipError", () => {
  test("git's one-line refusal, trimmed", () => {
    assert.equal(clipError("fatal: a branch named 'dev' already exists\n"), "fatal: a branch named 'dev' already exists");
    assert.equal(clipError("fatal: invalid reference: nope\n"), "fatal: invalid reference: nope");
  });

  test("a multi-line refusal becomes one paragraph: indented file lists and blank lines folded in", () => {
    assert.equal(
      clipError(DIRTY),
      "error: Your local changes to the following files would be overwritten by checkout: f.txt Please commit your changes or stash them before you switch branches. Aborting",
    );
  });

  test("nothing said (an empty stderr, whitespace only, null): empty text, never 'null' or 'undefined'", () => {
    assert.equal(clipError(""), "");
    assert.equal(clipError("  \n\t\n"), "");
    assert.equal(clipError(null), "");
    assert.equal(clipError(undefined), "");
  });

  test("a long refusal is cut to the length given (ellipsis included), marked with an ellipsis", () => {
    const long = "fatal: " + "x".repeat(500);
    const out = clipError(long, 40);
    assert.equal(out, "fatal: " + "x".repeat(32) + "…");
    assert.equal(out.length, 40);
  });

  test("a text exactly at the limit is not cut", () => {
    assert.equal(clipError("abcde", 5), "abcde");
  });

  test("the default length keeps a whole git refusal but stays a paragraph for a 360 px popup", () => {
    assert.ok(clipError(DIRTY).length < 300);
    assert.ok(clipError("y".repeat(5000)).length <= 300);
  });
});

describe("isNotRepository", () => {
  test("git's own answer outside a repository", () => {
    assert.equal(isNotRepository({ code: 128, stderr: "fatal: not a git repository (or any of the parent directories): .git\n", stdout: "" }), true);
    assert.equal(isNotRepository({ code: 128, stderr: "fatal: not a git repository (or any parent up to mount point /)\n", stdout: "" }), true);
  });

  test("a command that succeeded is not a failure, whatever its stderr says", () => {
    assert.equal(isNotRepository({ code: 0, stderr: "fatal: not a git repository\n", stdout: "" }), false);
  });

  test("any other refusal is not 'no repository': it may be a repo git could not read (ownership, a missing folder)", () => {
    assert.equal(isNotRepository({ code: 128, stderr: "fatal: detected dubious ownership in repository at '/x'\n", stdout: "" }), false);
    assert.equal(isNotRepository({ code: 1, stderr: "", stdout: "" }), false);
  });

  test("no result at all", () => {
    assert.equal(isNotRepository(null), false);
    assert.equal(isNotRepository(undefined), false);
  });
});
