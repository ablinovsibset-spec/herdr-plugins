// The git reads the pane header and the branches popup make, in one place: both views resolve the
// repository and read HEAD through this module, so a header and the list opened from it can never
// show two different repositories. It lives once next to logic.js; the installer copies it into
// both mod folders, so each view imports it as "./repo.js". What is pure (the argument lists,
// the parsers) is logic.js's; this file only runs the commands and hands git's output to them.

import { exec } from "herdr";
import {
  FOR_EACH_REF_ARGS,
  SYMBOLIC_REF_ARGS,
  REV_PARSE_SHORT_ARGS,
  REV_LIST_COUNT_ARGS,
  STATUS_PORCELAIN_ARGS,
  FETCH_ARGS,
  FETCH_TIMEOUT_MS,
  parseBranches,
  parseHead,
  parseAheadBehind,
  parseChangedCount,
  isNotRepository,
  clipError,
} from "./logic.js";

// How long the dirty check may take: `git status` on a cold, large worktree is the slowest read,
// and exec's default of 30 s is meant for quick commands.
const STATUS_TIMEOUT_MS = 60000;

// Both runs, finished: a place is not resolved while one of its runs still failed. The stock
// spaces sidebar's helper.
async function both(a, b) {
  const done = await Promise.allSettled([a, b]);
  const failed = done.find((d) => d.status === "rejected");
  if (failed) throw failed.reason;
  return done.map((d) => d.value);
}

/**
 * The repository a folder is in: `{ top, common }` — the worktree root (where git runs: switch,
 * status, for-each-ref) and the git common dir (where HEAD and the refs live, the folder to watch;
 * a linked worktree's is the main checkout's .git). null outside git, by git's own word.
 *
 * Rejects when git could not run at all (not installed, no such folder, a timeout) or refused for
 * another reason (a repository it will not read); the message is git's stderr.
 *
 * @param {string} cwd   a folder: a pane's cwd, or place(space, panes())
 * @returns {Promise<{ top: string, common: string }|null>}
 * @example
 * const repo = await resolveRepo(cwd);
 * if (!repo) hide();
 */
export async function resolveRepo(cwd) {
  // Two reads: a folder name may itself contain a newline, hence the single trailing one dropped.
  const [top, common] = await both(
    exec("git", ["rev-parse", "--path-format=absolute", "--show-toplevel"], { cwd }),
    exec("git", ["rev-parse", "--path-format=absolute", "--git-common-dir"], { cwd }),
  );
  if (top.code === 0 && common.code === 0) {
    return { top: top.stdout.replace(/\n$/, ""), common: common.stdout.replace(/\n$/, "") };
  }
  // Only git's own "no" means no repository; anything else is a repo it could not answer for.
  if (isNotRepository(top) || isNotRepository(common)) return null;
  throw new Error(clipError(top.code !== 0 ? top.stderr : common.stderr) || "git rev-parse failed.");
}

/**
 * Where HEAD is and how far the current branch is from its upstream: `{ head, counts }`, where
 * `head` is parseHead's shape (`{ name }`, `{ detached: true, short }` or null) and `counts` is
 * parseAheadBehind's (`{ ahead, behind }`, or null without an upstream).
 *
 * @param {string} top   the repository's worktree root (resolveRepo)
 * @returns {Promise<{ head: object|null, counts: object|null }>}
 * @example
 * const { head, counts } = await readHead(repo.top);
 */
export async function readHead(top) {
  // Three reads that each stand alone: symbolic-ref exits 1 when detached and rev-list exits 128
  // without an upstream, both expected, so only what they printed matters.
  const [branch, sha, counts] = await Promise.all([
    exec("git", SYMBOLIC_REF_ARGS, { cwd: top }),
    exec("git", REV_PARSE_SHORT_ARGS, { cwd: top }),
    exec("git", REV_LIST_COUNT_ARGS, { cwd: top }),
  ]);
  return {
    head: parseHead({ symbolicRef: branch.stdout, revParse: sha.stdout }),
    counts: counts.code === 0 ? parseAheadBehind(counts.stdout) : null,
  };
}

/**
 * Every local and remote branch the repository knows: parseBranches rows in git's own order
 * (orderBranches gives the order of the list). No fetch: what is known locally, at once.
 *
 * Rejects when git could not run, or refused (its stderr is the message).
 *
 * @param {string} top   the repository's worktree root (resolveRepo)
 * @returns {Promise<object[]>}
 * @example
 * const rows = orderBranches(await readBranches(repo.top), head?.name);
 */
export async function readBranches(top) {
  const r = await exec("git", FOR_EACH_REF_ARGS, { cwd: top });
  if (r.code !== 0) throw new Error(clipError(r.stderr) || "git for-each-ref failed.");
  return parseBranches(r.stdout);
}

/**
 * Asks every remote of the repository for their branches: FETCH_ARGS (all remotes, pruned, no
 * tags, credential prompts refused instead of waited for). The refusal comes back as the result,
 * not as a rejection — git's own stderr is what the fetch button's toast says — and only a fetch
 * that could not run at all (git missing, the folder gone, a timeout) rejects. A repository
 * without remotes fetches nothing and succeeds. Nothing here touches the worktree; the popup
 * re-reads its list after a fetch, and new refs wake the pane headers' watches on the git folder,
 * so their markers follow on their own.
 *
 * @param {string} top   the repository's worktree root (resolveRepo)
 * @returns {Promise<{ code: number, stdout: string, stderr: string }>}  an ExecResult
 * @example
 * const r = await fetchRemote(repo.top);
 * if (r.code !== 0) notify({ title: "Fetch", body: clipError(r.stderr), level: "error" });
 */
export async function fetchRemote(top) {
  return exec("git", FETCH_ARGS, { cwd: top, timeout: FETCH_TIMEOUT_MS });
}

/**
 * How many uncommitted changes the worktree has (staged, unstaged, untracked): 0 when clean, null
 * when git could not tell. Runs with STATUS_PORCELAIN_ARGS, which leaves `.git` untouched: a plain
 * `git status` rewrites the index and would wake the folder watch on `.git` on every refresh.
 *
 * @param {string} top   the repository's worktree root (resolveRepo)
 * @returns {Promise<number|null>}
 * @example
 * const dirty = dirtyMarker(await readDirty(repo.top));
 */
export async function readDirty(top) {
  const r = await exec("git", STATUS_PORCELAIN_ARGS, { cwd: top, timeout: STATUS_TIMEOUT_MS });
  return r.code === 0 ? parseChangedCount(r.stdout) : null;
}
