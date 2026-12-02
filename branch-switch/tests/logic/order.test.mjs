// orderBranches and groupBranches: the order of the branch list and its sections.
import { test, describe } from "node:test";
import assert from "node:assert/strict";
import { orderBranches, groupBranches } from "../../mods/branches/logic.js";
import { local, remote, seeded } from "./fixtures.mjs";

const names = (rows) => rows.map((row) => row.name);

// A repo with a tie in the dates (main and zeta), two remotes and slashes in names, in no order.
const ROWS = [
  remote("upstream", "b", 1),
  local("main", 500),
  remote("origin", "dev", 1),
  local("feature/login", 900),
  remote("upstream", "a", 1),
  local("develop", 700),
  remote("origin", "main", 1),
  local("old", 100),
  remote("origin", "feature/x", 1),
  local("zeta", 500),
];
const REMOTES = ["origin/dev", "origin/feature/x", "origin/main", "upstream/a", "upstream/b"];
// develop pinned, then locals by date (main before zeta on a tie), then origin, then upstream.
const ORDERED = ["develop", "feature/login", "main", "zeta", "old", ...REMOTES];
// The same rows with no branch pinned (HEAD detached): every local is in the date order.
const UNPINNED = ["feature/login", "develop", "main", "zeta", "old", ...REMOTES];

describe("orderBranches", () => {
  test("current first, then locals by date, then origin, then the other remotes", () => {
    assert.deepEqual(names(orderBranches(ROWS, "develop")), ORDERED);
  });

  test("only the current branch is flagged current", () => {
    const flagged = orderBranches(ROWS, "develop").filter((row) => row.current);
    assert.deepEqual(names(flagged), ["develop"]);
    assert.equal(orderBranches(ROWS, "develop")[0].current, true);
  });

  test("without a current branch (detached HEAD) nothing is pinned and every local is listed by date", () => {
    assert.deepEqual(names(orderBranches(ROWS, null)), UNPINNED);
    assert.equal(orderBranches(ROWS, null).some((row) => row.current), false);
    assert.deepEqual(names(orderBranches(ROWS, undefined)), UNPINNED);
  });

  test("a current branch that is not among the rows pins nothing", () => {
    assert.deepEqual(names(orderBranches(ROWS, "missing")), UNPINNED);
  });

  test("a remote branch can never be the current one", () => {
    const ordered = orderBranches(ROWS, "origin/main");
    assert.equal(ordered.some((row) => row.current), false);
  });

  test("locals with one date are ordered by name", () => {
    const rows = [local("zeta", 5), local("Beta", 5), local("alpha", 5)];
    assert.deepEqual(names(orderBranches(rows, null)), ["Beta", "alpha", "zeta"]);
  });

  test("other remotes come by remote name, branches alphabetical inside each", () => {
    const rows = [remote("zeta", "b", 1), remote("alpha", "z", 1), remote("zeta", "a", 1), remote("alpha", "a", 1)];
    assert.deepEqual(names(orderBranches(rows, null)), ["alpha/a", "alpha/z", "zeta/a", "zeta/b"]);
  });

  test("empty input gives an empty list", () => {
    assert.deepEqual(orderBranches([], "main"), []);
  });

  test("the input rows are left as they were", () => {
    const before = JSON.stringify(ROWS);
    orderBranches(ROWS, "develop");
    assert.equal(JSON.stringify(ROWS), before);
  });

  test("ordering an already ordered list with another current branch moves the pin and clears the old one", () => {
    const once = orderBranches(ROWS, "develop");
    const twice = orderBranches(once, "old");
    assert.deepEqual(names(twice), ["old", "feature/login", "develop", "main", "zeta", ...REMOTES]);
    assert.deepEqual(names(twice.filter((row) => row.current)), ["old"]);
  });

  test("the order does not depend on the input order (total and stable)", () => {
    const random = seeded(7);
    for (let round = 0; round < 20; round += 1) {
      const shuffled = [...ROWS];
      for (let i = shuffled.length - 1; i > 0; i -= 1) {
        const j = Math.floor(random() * (i + 1));
        [shuffled[i], shuffled[j]] = [shuffled[j], shuffled[i]];
      }
      assert.deepEqual(names(orderBranches(shuffled, "develop")), ORDERED, `permutation ${round}`);
    }
  });
});

describe("groupBranches", () => {
  test("consecutive rows form a section each: current, local, one per remote", () => {
    const groups = groupBranches(orderBranches(ROWS, "develop"));
    assert.deepEqual(
      groups.map((group) => [group.key, group.remote ?? null, names(group.rows)]),
      [
        ["current", null, ["develop"]],
        ["local", null, ["feature/login", "main", "zeta", "old"]],
        ["remote", "origin", ["origin/dev", "origin/feature/x", "origin/main"]],
        ["remote", "upstream", ["upstream/a", "upstream/b"]],
      ],
    );
  });

  test("a section without rows is not there at all", () => {
    const localsOnly = groupBranches(orderBranches([local("main", 1), local("dev", 2)], "main"));
    assert.deepEqual(localsOnly.map((group) => group.key), ["current", "local"]);
    const detached = groupBranches(orderBranches(ROWS, null));
    assert.deepEqual(detached.map((group) => group.key), ["local", "remote", "remote"]);
    assert.deepEqual(groupBranches([]), []);
  });

  test("remote groups carry their remote name, the others do not", () => {
    const groups = groupBranches(orderBranches(ROWS, "develop"));
    assert.deepEqual(groups.map((group) => group.remote), [undefined, undefined, "origin", "upstream"]);
    assert.equal("remote" in groups[0], false);
  });
});
