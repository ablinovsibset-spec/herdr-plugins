// switchArgs: the `git switch` command for a chosen row of the list.
import { test, describe } from "node:test";
import assert from "node:assert/strict";
import { orderBranches, switchArgs, parseBranches } from "../../mods/branches/logic.js";
import { local, remote } from "./fixtures.mjs";

const ROWS = [
  local("main", 3),
  local("feature/x", 2),
  remote("origin", "main", 1),
  remote("origin", "dev", 1),
  remote("origin", "Feature/y", 1),
  remote("upstream", "feature/x", 1),
  remote("upstream", "release/1.2", 1),
];
const LIST = orderBranches(ROWS, "main");
const pick = (name) => LIST.find((row) => row.name === name);

describe("switchArgs", () => {
  test("a local branch: switch <name>", () => {
    assert.deepEqual(switchArgs(pick("feature/x"), LIST), ["switch", "feature/x"]);
  });

  test("a remote branch without a local twin: switch -c <name> --track <remote>/<name>", () => {
    assert.deepEqual(switchArgs(pick("upstream/release/1.2"), LIST), [
      "switch",
      "-c",
      "release/1.2",
      "--track",
      "upstream/release/1.2",
    ]);
    assert.deepEqual(switchArgs(pick("origin/dev"), LIST), ["switch", "-c", "dev", "--track", "origin/dev"]);
  });

  test("a remote branch whose local twin exists: switch <local name>", () => {
    assert.deepEqual(switchArgs(pick("origin/main"), LIST), ["switch", "main"]);
    assert.deepEqual(switchArgs(pick("upstream/feature/x"), LIST), ["switch", "feature/x"]);
  });

  test("a twin is the same name exactly, case included", () => {
    assert.deepEqual(switchArgs(pick("origin/Feature/y"), LIST), ["switch", "-c", "Feature/y", "--track", "origin/Feature/y"]);
  });

  test("the current branch: no command at all (null)", () => {
    assert.equal(switchArgs(pick("main"), LIST), null);
  });

  test("a row not flagged current is switched to even if it is the current branch's name", () => {
    // The flag is what decides: a row from parseBranches alone carries no pin.
    assert.deepEqual(switchArgs(local("main", 3), ROWS), ["switch", "main"]);
  });

  test("every call returns a new array, safe to hand to exec", () => {
    const first = switchArgs(pick("origin/dev"), LIST);
    const second = switchArgs(pick("origin/dev"), LIST);
    assert.deepEqual(first, second);
    assert.notEqual(first, second);
  });

  test("rows straight from git output, end to end", () => {
    const output = "refs/heads/main\t3\t\nrefs/remotes/origin/dev\t1\t\nrefs/remotes/origin/main\t1\t\n";
    const list = orderBranches(parseBranches(output), "main");
    assert.deepEqual(switchArgs(list[0], list), null);
    assert.deepEqual(switchArgs(list[1], list), ["switch", "-c", "dev", "--track", "origin/dev"]);
    assert.deepEqual(switchArgs(list[2], list), ["switch", "main"]);
  });
});
