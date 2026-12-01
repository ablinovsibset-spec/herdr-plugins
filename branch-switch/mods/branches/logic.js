// Pure branch logic for the `branches` mod and the status-bar branch label: git argument
// lists, parsers for git output, the order and filter of the branch list, the arguments of a
// `git switch`, and the status-bar markers. No imports, no I/O, no DOM: everything here is a
// function of its input, so it runs unchanged in Herdr's QuickJS mod runtime and under
// `node --test` (tests/logic/*.test.mjs).

// Git argument lists. The caller runs them (`exec("git", ARGS, { cwd })`) and hands the stdout
// to the parsers below, so a command and its parser cannot drift apart.

/**
 * `git for-each-ref` over local and remote branches, one TAB-separated line per ref, fields in
 * this order: `<refname>\t<committerdate:unix>\t<upstream:track>\t<symref>`.
 *
 * The full refname (not `:short`) tells a local branch from a remote one, which short names
 * cannot (`feature/x` is a local branch, `origin/x` a remote one; `origin/HEAD` even shortens
 * to `origin`, and a tag named `main` makes `refs/heads/main` shorten to `heads/main`).
 * `%(symref)` is empty for a real branch and names the target for a symbolic ref such as
 * `origin/HEAD`; parseBranches drops those rows.
 */
export const FOR_EACH_REF_ARGS = Object.freeze([
  "for-each-ref",
  "--format=%(refname)%09%(committerdate:unix)%09%(upstream:track)%09%(symref)",
  "refs/heads",
  "refs/remotes",
]);

/** `git symbolic-ref -q HEAD`: `refs/heads/<branch>` (exit 0) on a branch, nothing (exit 1) when detached. */
export const SYMBOLIC_REF_ARGS = Object.freeze(["symbolic-ref", "-q", "HEAD"]);

/** `git rev-parse --short HEAD`: the abbreviated commit SHA, for a detached HEAD. */
export const REV_PARSE_SHORT_ARGS = Object.freeze(["rev-parse", "--short", "HEAD"]);

/**
 * `git rev-list --left-right --count HEAD...@{upstream}`: `<ahead>\t<behind>` of the current
 * branch against its upstream. Fails (exit 128, nothing on stdout) when there is no upstream.
 */
export const REV_LIST_COUNT_ARGS = Object.freeze(["rev-list", "--left-right", "--count", "HEAD...@{upstream}"]);

/**
 * `git status --porcelain`: one line per uncommitted change (staged, unstaged, untracked).
 * For a label that cannot read the shared repository scan of the Files/Changes panels.
 * The flags before the subcommand matter: a plain `git status` rewrites `.git/index`, which
 * would re-trigger the folder watch on `.git` and loop; this leaves `.git` untouched.
 */
export const STATUS_PORCELAIN_ARGS = Object.freeze(["--no-optional-locks", "-c", "core.fsmonitor=false", "status", "--porcelain"]);

// Parsing git output

/**
 * A branch as the list shows it.
 *
 * @typedef {object} BranchRow
 * @property {string} name       What the list shows: `main`, or `origin/main` for a remote branch.
 * @property {"local"|"remote"} kind
 * @property {string} [remote]   Remote rows only: the remote's name, `origin`.
 * @property {string} [branch]   Remote rows only: the name without the remote, `main`.
 * @property {number} date       Committer date of the branch tip, unix seconds (0 when unknown).
 * @property {number} ahead      Commits the branch has that its upstream lacks (0 for remote rows).
 * @property {number} behind     Commits the upstream has that the branch lacks (0 for remote rows).
 * @property {boolean} gone      The upstream is configured but its ref no longer exists.
 * @property {boolean} current   Set by orderBranches: this is the checked-out branch.
 */

const LOCAL_PREFIX = "refs/heads/";
const REMOTE_PREFIX = "refs/remotes/";

/** The committer date as a number: git prints unix seconds; anything else is "unknown" (0). */
function unixSeconds(date) {
  const seconds = Number(date);
  return Number.isFinite(seconds) ? seconds : 0;
}

/**
 * `%(upstream:track)` as counters: `` (no upstream, or in sync), `[ahead N]`, `[behind M]`,
 * `[ahead N, behind M]` or `[gone]`. A tag this does not know reads as no counters.
 */
function parseTrack(track) {
  if (track === "[gone]") return { ahead: 0, behind: 0, gone: true };
  const ahead = /ahead (\d+)/.exec(track);
  const behind = /behind (\d+)/.exec(track);
  return { ahead: ahead ? Number(ahead[1]) : 0, behind: behind ? Number(behind[1]) : 0, gone: false };
}

/**
 * `<remote>/HEAD` is where a remote's default branch points, not a branch of its own. It is
 * normally a symbolic ref (caught through `%(symref)` in parseRow); this catches one that
 * is a plain ref too.
 */
const isSymbolicHead = (branch) => branch === "HEAD" || branch.endsWith("/HEAD");

/** One line of for-each-ref output as a row, or null for a ref the list never shows. */
function parseRow(refname, date, track, symref) {
  // A symbolic ref is where another ref points (`origin/HEAD`), not a branch.
  if (symref) return null;
  if (refname.startsWith(LOCAL_PREFIX)) {
    const name = refname.slice(LOCAL_PREFIX.length);
    if (!name) return null;
    return { name, kind: "local", date: unixSeconds(date), ...parseTrack(track), current: false };
  }
  if (refname.startsWith(REMOTE_PREFIX)) {
    // The first segment after refs/remotes/ is the remote's name.
    const path = refname.slice(REMOTE_PREFIX.length).split("/");
    const remote = path[0];
    const branch = path.slice(1).join("/");
    if (!remote || !branch || isSymbolicHead(branch)) return null;
    // Counters are a local branch's own, against its upstream; a remote row has none.
    return {
      name: `${remote}/${branch}`,
      kind: "remote",
      remote,
      branch,
      date: unixSeconds(date),
      ahead: 0,
      behind: 0,
      gone: false,
      current: false,
    };
  }
  return null;
}

/**
 * The stdout of `git FOR_EACH_REF_ARGS` as rows, in git's order (orderBranches gives the
 * order of the list). Symbolic refs (`origin/HEAD`) and lines that are not refs are skipped;
 * empty output gives an empty list.
 *
 * @param {string} output
 * @returns {BranchRow[]}
 * @example
 * parseBranches("refs/heads/main\t1700000000\t[ahead 2]\t\n")
 * // [{ name: "main", kind: "local", date: 1700000000, ahead: 2, behind: 0, gone: false, current: false }]
 */
export function parseBranches(output) {
  const rows = [];
  for (const line of (output ?? "").split(/\r?\n/)) {
    const [refname, date, track = "", symref = ""] = line.split("\t");
    const row = parseRow(refname, date, track, symref);
    if (row) rows.push(row);
  }
  return rows;
}

/**
 * Where HEAD is, from the stdout of `git SYMBOLIC_REF_ARGS` and `git REV_PARSE_SHORT_ARGS`:
 * `{ name }` on a branch, `{ detached: true, short }` on a detached HEAD (the abbreviated SHA),
 * or null when neither said anything (not a git repository: the label hides). The exit codes
 * need not be looked at.
 *
 * @param {{ symbolicRef: string, revParse: string }} output  the two stdouts
 * @returns {{ name: string }|{ detached: true, short: string }|null}
 * @example
 * const head = parseHead({ symbolicRef: branch.stdout, revParse: sha.stdout });
 * head?.detached ? head.short : head?.name
 */
export function parseHead({ symbolicRef, revParse } = {}) {
  const branch = /^refs\/heads\/(.+)$/.exec((symbolicRef ?? "").trim());
  if (branch) return { name: branch[1] };
  const sha = /^[0-9a-f]+$/i.exec((revParse ?? "").trim());
  return sha ? { detached: true, short: sha[0] } : null;
}

/**
 * The stdout of `git REV_LIST_COUNT_ARGS` as counters: left of the tab is ahead, right is
 * behind. Null when it is not two numbers, which is what a failed command gives (no upstream).
 *
 * @param {string} output
 * @returns {{ ahead: number, behind: number }|null}
 * @example
 * const counts = r.code === 0 ? parseAheadBehind(r.stdout) : null; // null: no upstream
 */
export function parseAheadBehind(output) {
  const counts = /^\s*(\d+)\s+(\d+)\s*$/.exec(output ?? "");
  return counts ? { ahead: Number(counts[1]), behind: Number(counts[2]) } : null;
}

/**
 * How many uncommitted changes `git STATUS_PORCELAIN_ARGS` reported: one line per change.
 *
 * @param {string} output
 * @returns {number}
 * @example
 * dirtyMarker(parseChangedCount(r.stdout))
 */
export function parseChangedCount(output) {
  return (output ?? "").split(/\r?\n/).filter((line) => line.trim() !== "").length;
}

// The branch list: order, filter, sections

/** Code-point order (`<`), the order git itself lists refs in: the same in every engine. */
function compare(a, b) {
  return a < b ? -1 : a > b ? 1 : 0;
}

const byName = (a, b) => compare(a.name, b.name);
const newestFirst = (a, b) => b.date - a.date || byName(a, b);
const byRemoteThenName = (a, b) => compare(a.remote, b.remote) || byName(a, b);

/**
 * The rows in the order of the list: the current branch first and flagged `current`, then the
 * other local branches by commit date (newest first, ties by name), then `origin/*` by name,
 * then the other remotes by remote name with their branches by name. Remote rows keep their
 * full `remote/name`. Returns new rows; the input is left as it was.
 *
 * @param {BranchRow[]} rows            as parseBranches returned them
 * @param {string|null} [currentName]   the checked-out branch (parseHead().name); null or
 *                                      omitted when HEAD is detached
 * @returns {BranchRow[]}
 * @example
 * orderBranches(parseBranches(output), head.name)
 */
export function orderBranches(rows, currentName) {
  const flat = rows.map((row) => ({ ...row, current: row.kind === "local" && row.name === currentName }));
  const locals = flat.filter((row) => row.kind === "local" && !row.current).sort(newestFirst);
  const origin = flat.filter((row) => row.remote === "origin").sort(byName);
  const others = flat.filter((row) => row.kind === "remote" && row.remote !== "origin").sort(byRemoteThenName);
  return [...flat.filter((row) => row.current), ...locals, ...origin, ...others];
}

/**
 * The rows whose name contains `query`, regardless of case: the same rows in the same order
 * (the current branch stays first when it matches). An empty or blank query keeps every row.
 * A group left empty is simply absent, and groupBranches draws no section for it.
 *
 * @param {BranchRow[]} rows   an ordered list (orderBranches)
 * @param {string} query       what the user typed in the filter field
 * @returns {BranchRow[]}      a new array; the input is left as it was
 * @example
 * filterBranches(orderBranches(parseBranches(output), head.name), "feat")
 */
export function filterBranches(rows, query) {
  const needle = (query ?? "").trim().toLowerCase();
  return needle ? rows.filter((row) => row.name.toLowerCase().includes(needle)) : [...rows];
}

/**
 * Consecutive rows of a list (orderBranches, then filterBranches) that belong to one section
 * of the list, in list order: `{ key: "current" | "local" | "remote", remote, rows }`, where
 * `remote` (the remote's name) is present on remote sections only. A section without rows is
 * not in the result, so an empty list gives no sections.
 *
 * @param {BranchRow[]} rows
 * @returns {{ key: "current"|"local"|"remote", remote?: string, rows: BranchRow[] }[]}
 * @example
 * for (const section of groupBranches(filterBranches(rows, query))) drawHeader(section);
 */
export function groupBranches(rows) {
  const groups = [];
  for (const row of rows) {
    const key = row.current ? "current" : row.kind;
    const last = groups[groups.length - 1];
    if (last && last.key === key && last.remote === row.remote) {
      last.rows.push(row);
      continue;
    }
    const group = { key, rows: [row] };
    if (row.remote) group.remote = row.remote;
    groups.push(group);
  }
  return groups;
}

// Switching

/**
 * The arguments of the `git switch` that checks out `row`, or null when there is nothing to
 * run (the current branch: the list just closes). A local branch is switched to by name; a
 * remote branch without a local twin becomes a new local branch of the same name tracking
 * it; one with a twin switches to the twin, since git would refuse the remote ref. No stash
 * and no checks: a refusal (a dirty tree, a branch checked out in another worktree) is git's
 * stderr, for the caller to show.
 *
 * @param {BranchRow} row      the row the user chose
 * @param {BranchRow[]} rows   the whole list the row comes from, to look for a local twin
 * @returns {string[]|null}    a new array each time, ready for `exec("git", args, { cwd })`
 * @example
 * const args = switchArgs(row, rows);
 * if (args) await exec("git", args, { cwd: repo, timeout: 60000 });
 */
export function switchArgs(row, rows) {
  if (row.current) return null;
  if (row.kind === "local") return ["switch", row.name];
  const hasTwin = rows.some((other) => other.kind === "local" && other.name === row.branch);
  return hasTwin ? ["switch", row.branch] : ["switch", "-c", row.branch, "--track", row.name];
}

// Markers

/**
 * How far a branch is from its upstream, as text: `↑N ↓M` (git's "ahead N, behind M" order),
 * only the non-zero half when the other is zero, and nothing when both are zero or the counts
 * are unknown (no upstream). Takes what parseAheadBehind or parseBranches produced.
 *
 * @param {{ ahead: number, behind: number }|null} [counts]
 * @returns {string}
 * @example
 * syncMarker(parseAheadBehind("2\t1\n")) // "↑2 ↓1"
 */
export function syncMarker(counts) {
  if (!counts) return "";
  const parts = [];
  if (counts.ahead > 0) parts.push(`↑${counts.ahead}`);
  if (counts.behind > 0) parts.push(`↓${counts.behind}`);
  return parts.join(" ");
}

/**
 * `*` from the first uncommitted change on; nothing on a clean tree or without a count.
 *
 * @param {number} [changed]   parseChangedCount(r.stdout), or a change count from the shared
 *                             repository scan
 * @returns {string}
 * @example
 * dirtyMarker(parseChangedCount(r.stdout)) // "*"
 */
export function dirtyMarker(changed) {
  return changed > 0 ? "*" : "";
}

/**
 * The marker of one row of the list: a local branch's own `↑N ↓M` against its upstream
 * (nothing when in sync, gone or without an upstream); remote rows never have one.
 *
 * @param {BranchRow} row
 * @returns {string}
 * @example
 * rows.map((row) => ({ name: row.name, marker: rowMarker(row) }))
 */
export function rowMarker(row) {
  return row.kind === "local" ? syncMarker(row) : "";
}
