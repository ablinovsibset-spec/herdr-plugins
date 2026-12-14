// The git argument lists: the contract between logic.js and the code that runs git.
import { test, describe } from "node:test";
import assert from "node:assert/strict";
import {
  FOR_EACH_REF_ARGS,
  SYMBOLIC_REF_ARGS,
  REV_PARSE_SHORT_ARGS,
  REV_LIST_COUNT_ARGS,
  STATUS_PORCELAIN_ARGS,
  FETCH_ARGS,
  FETCH_TIMEOUT_MS,
  parseBranches,
} from "../../mods/branches/logic.js";
import { local, remote } from "./fixtures.mjs";

const LISTS = { FOR_EACH_REF_ARGS, SYMBOLIC_REF_ARGS, REV_PARSE_SHORT_ARGS, REV_LIST_COUNT_ARGS, STATUS_PORCELAIN_ARGS, FETCH_ARGS };

describe("git argument lists", () => {
  test("each is a frozen array of non-empty strings, without the program name", () => {
    for (const [name, args] of Object.entries(LISTS)) {
      assert.ok(Object.isFrozen(args), name);
      assert.ok(args.length > 1 && args.every((arg) => typeof arg === "string" && arg !== ""), name);
    }
  });

  test("FOR_EACH_REF_ARGS: one for-each-ref over refs/heads and refs/remotes with refname, date, track and symref", () => {
    assert.deepEqual(FOR_EACH_REF_ARGS, [
      "for-each-ref",
      "--format=%(refname)%09%(committerdate:unix)%09%(upstream:track)%09%(symref)",
      "refs/heads",
      "refs/remotes",
    ]);
  });

  test("the pane header's commands", () => {
    assert.deepEqual(SYMBOLIC_REF_ARGS, ["symbolic-ref", "-q", "HEAD"]);
    assert.deepEqual(REV_PARSE_SHORT_ARGS, ["rev-parse", "--short", "HEAD"]);
    assert.deepEqual(REV_LIST_COUNT_ARGS, ["rev-list", "--left-right", "--count", "HEAD...@{upstream}"]);
  });

  test("the dirty check takes no locks and wakes no fsmonitor: it must not touch .git and re-trigger the folder watch", () => {
    assert.deepEqual(STATUS_PORCELAIN_ARGS, ["--no-optional-locks", "-c", "core.fsmonitor=false", "status", "--porcelain"]);
  });

  test("FETCH_ARGS: every remote, pruned, without tags, credential prompts refused instead of waited for", () => {
    // The config flag before the subcommand, as STATUS_PORCELAIN_ARGS puts it; exec has no
    // environment for GIT_TERMINAL_PROMPT, so -c carries the refusal. A repository without
    // remotes exits 0: the quiet no-op the popup's fetch button relies on.
    assert.deepEqual(FETCH_ARGS, ["-c", "credential.interactive=false", "fetch", "--all", "--prune", "--no-tags"]);
  });

  test("FETCH_TIMEOUT_MS: explicit, above exec's 30 s default, within its 10 min cap", () => {
    assert.ok(Number.isInteger(FETCH_TIMEOUT_MS));
    assert.ok(FETCH_TIMEOUT_MS > 30000, "above the default");
    assert.ok(FETCH_TIMEOUT_MS <= 600000, "at most the cap");
  });

  test("parseBranches reads exactly the fields FOR_EACH_REF_ARGS asks git for", () => {
    // Stand in for git: fill the format's atoms the way for-each-ref would.
    const render = (refname, date, track, symref = "") =>
      FOR_EACH_REF_ARGS[1].slice("--format=".length)
        .replace("%(refname)", refname)
        .replace("%(committerdate:unix)", date)
        .replace("%(upstream:track)", track)
        .replace("%(symref)", symref)
        .split("%09")
        .join("\t");
    const lines =
      render("refs/heads/main", "1700000000", "[ahead 1]") + "\n" + render("refs/remotes/origin/main", "1700000000", "") + "\n";
    assert.deepEqual(parseBranches(lines), [
      local("main", 1700000000, { ahead: 1 }),
      remote("origin", "main", 1700000000),
    ]);
    assert.deepEqual(parseBranches(render("refs/remotes/origin/HEAD", "1700000000", "", "refs/remotes/origin/main") + "\n"), []);
  });
});
