// Shared inputs for the logic tests. Plain data in the public shapes of logic.js, so a test
// reads as "this git output, these rows" without a fixture generator hiding anything.
//
// Not named *.test.mjs on purpose: the runner's glob must not pick it up.

/** A local branch row as parseBranches would produce it for a branch without upstream news. */
export function local(name, date, extra = {}) {
  return { name, kind: "local", date, ahead: 0, behind: 0, gone: false, current: false, ...extra };
}

/** A remote branch row: `remote("origin", "main", d)` is the row for refs/remotes/origin/main. */
export function remote(remote, branch, date) {
  return {
    name: `${remote}/${branch}`,
    kind: "remote",
    remote,
    branch,
    date,
    ahead: 0,
    behind: 0,
    gone: false,
    current: false,
  };
}

/**
 * What `git for-each-ref` (FOR_EACH_REF_ARGS) prints for a repo holding every upstream state:
 * full refname, committer date in unix seconds, upstream track, symref (set on symbolic refs
 * only). Captured from real git; the dates are fake; `alias` and both `HEAD` refs must drop out.
 */
export const FOR_EACH_REF_OUTPUT = [
  "refs/heads/ahead\t1000000002\t[ahead 1]\t",
  "refs/heads/alias\t1000000001\t\trefs/heads/main",
  "refs/heads/behind\t1000000000\t[behind 1]\t",
  "refs/heads/both\t1000000003\t[ahead 1, behind 1]\t",
  "refs/heads/feature/local\t1000000000\t\t",
  "refs/heads/gone\t1000000000\t[gone]\t",
  "refs/heads/main\t1000000001\t\t",
  "refs/heads/plain\t1000000000\t\t",
  "refs/heads/synced\t1000000000\t\t",
  "refs/remotes/foo/bar/HEAD\t1000000001\t\t",
  "refs/remotes/foo/bar/baz\t1000000001\t\t",
  "refs/remotes/origin/HEAD\t1000000001\t\trefs/remotes/origin/main",
  "refs/remotes/origin/feature/x\t1000000000\t\t",
  "refs/remotes/origin/main\t1000000001\t\t",
  "refs/remotes/origin/other\t1000000000\t\t",
  "refs/remotes/upstream/main\t1000000000\t\t",
  "refs/remotes/upstream/release/1\t1000000000\t\t",
].join("\n") + "\n";

/** The rows FOR_EACH_REF_OUTPUT must parse into, in git's own order (the symbolic refs dropped). */
export const FOR_EACH_REF_ROWS = [
  local("ahead", 1000000002, { ahead: 1 }),
  local("behind", 1000000000, { behind: 1 }),
  local("both", 1000000003, { ahead: 1, behind: 1 }),
  local("feature/local", 1000000000),
  local("gone", 1000000000, { gone: true }),
  local("main", 1000000001),
  local("plain", 1000000000),
  local("synced", 1000000000),
  remote("foo", "bar/baz", 1000000001),
  remote("origin", "feature/x", 1000000000),
  remote("origin", "main", 1000000001),
  remote("origin", "other", 1000000000),
  remote("upstream", "main", 1000000000),
  remote("upstream", "release/1", 1000000000),
];

/** Deterministic pseudo-random numbers (a tiny LCG): the property tests must not flake. */
export function seeded(seed) {
  let state = seed >>> 0;
  return () => {
    state = (Math.imul(state, 1664525) + 1013904223) >>> 0;
    return state / 2 ** 32;
  };
}

/** `list` in the same relative order as in `of` (the "filter never reorders" check). */
export function isSubsequence(list, of) {
  let at = 0;
  for (const item of list) {
    while (at < of.length && of[at] !== item) at += 1;
    if (at === of.length) return false;
    at += 1;
  }
  return true;
}
