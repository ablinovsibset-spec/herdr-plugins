// parseBranches: the output of `git for-each-ref` (FOR_EACH_REF_ARGS) as branch rows.
import { test, describe } from "node:test";
import assert from "node:assert/strict";
import { parseBranches } from "../../mods/branches/logic.js";
import { FOR_EACH_REF_OUTPUT, FOR_EACH_REF_ROWS, local, remote } from "./fixtures.mjs";

// One line as FOR_EACH_REF_ARGS prints it: refname, committer date, upstream track, symref.
const line = (refname, date, track = "", symref = "") => [refname, date, track, symref].join("\t") + "\n";
const names = (rows) => rows.map((row) => row.name);

describe("parseBranches", () => {
  test("a full capture from real git parses into the expected rows", () => {
    assert.deepEqual(parseBranches(FOR_EACH_REF_OUTPUT), FOR_EACH_REF_ROWS);
  });

  test("a local branch: kind local, a numeric unix date, no counters, not current", () => {
    assert.deepEqual(parseBranches(line("refs/heads/main", "1700000000")), [local("main", 1700000000)]);
  });

  test("a remote branch keeps its full name and says which remote it is from", () => {
    assert.deepEqual(parseBranches(line("refs/remotes/origin/main", "1700000000")), [
      remote("origin", "main", 1700000000),
    ]);
  });

  test("names keep their slashes", () => {
    const rows = parseBranches(
      line("refs/heads/feature/login", "1") + line("refs/remotes/upstream/release/1.2", "1"),
    );
    assert.deepEqual(rows, [local("feature/login", 1), remote("upstream", "release/1.2", 1)]);
  });

  test("an empty track field means no counters (no upstream, or in sync)", () => {
    assert.deepEqual(parseBranches(line("refs/heads/main", "1", "")), [local("main", 1)]);
  });

  test("[ahead N]", () => {
    assert.deepEqual(parseBranches(line("refs/heads/main", "1", "[ahead 3]")), [local("main", 1, { ahead: 3 })]);
  });

  test("[behind M]", () => {
    assert.deepEqual(parseBranches(line("refs/heads/main", "1", "[behind 2]")), [local("main", 1, { behind: 2 })]);
  });

  test("[ahead N, behind M]", () => {
    assert.deepEqual(parseBranches(line("refs/heads/main", "1", "[ahead 3, behind 2]")), [
      local("main", 1, { ahead: 3, behind: 2 }),
    ]);
  });

  test("[gone] sets gone and leaves the counters at zero", () => {
    assert.deepEqual(parseBranches(line("refs/heads/main", "1", "[gone]")), [local("main", 1, { gone: true })]);
  });

  test("a track tag git may invent later ([stale]) is read as no counters", () => {
    assert.deepEqual(parseBranches(line("refs/heads/main", "1", "[stale]")), [local("main", 1)]);
  });

  test("remote rows carry no counters even when the track field has text", () => {
    assert.deepEqual(parseBranches(line("refs/remotes/origin/main", "1", "[ahead 1]")), [
      remote("origin", "main", 1),
    ]);
  });

  test("a symbolic ref (`%(symref)` set) is left out, local or remote, whatever it points at", () => {
    const rows = parseBranches(
      line("refs/remotes/origin/HEAD", "3", "", "refs/remotes/origin/main") +
        line("refs/heads/alias", "3", "", "refs/heads/main") +
        line("refs/remotes/origin/main", "2"),
    );
    assert.deepEqual(names(rows), ["origin/main"]);
  });

  test("a `<remote>/HEAD` that is not a symbolic ref is left out all the same, at any depth", () => {
    const rows = parseBranches(
      line("refs/remotes/origin/HEAD", "3") + line("refs/remotes/foo/bar/HEAD", "3") + line("refs/remotes/foo/bar/baz", "3"),
    );
    assert.deepEqual(rows, [remote("foo", "bar/baz", 3)]);
  });

  test("refs outside refs/heads and refs/remotes are ignored", () => {
    const rows = parseBranches(line("refs/tags/v1", "1") + line("refs/heads/main", "1") + line("refs/pull/1/head", "1"));
    assert.deepEqual(names(rows), ["main"]);
  });

  test("a trailing newline is fine, empty output gives no rows", () => {
    assert.deepEqual(parseBranches(""), []);
    assert.deepEqual(parseBranches("\n"), []);
    assert.deepEqual(parseBranches(null), []);
  });

  test("CRLF line endings are tolerated", () => {
    assert.deepEqual(parseBranches("refs/heads/main\t1\t\t\r\nrefs/heads/dev\t2\t\t\r\n"), [
      local("main", 1),
      local("dev", 2),
    ]);
  });

  test("a date git could not print reads as 0, so the row sorts as the oldest", () => {
    assert.deepEqual(parseBranches(line("refs/heads/broken", "")), [local("broken", 0)]);
    assert.deepEqual(parseBranches(line("refs/heads/broken", "never")), [local("broken", 0)]);
  });

  test("a line with fewer fields than the format has reads the missing ones as empty", () => {
    assert.deepEqual(parseBranches("refs/heads/main\t1\n"), [local("main", 1)]);
  });

  test("a line that is not a ref line (an error on stdout) is skipped, the rest is kept", () => {
    assert.deepEqual(parseBranches("fatal: bad revision\nrefs/heads/main\t1\t\n"), [local("main", 1)]);
  });
});
