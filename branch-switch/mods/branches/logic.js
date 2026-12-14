// Pure branch logic for the `branches` popup and the pane header's branch name: git argument
// lists, parsers for git output, the order, filter and height of the branch list, the arguments
// of a `git switch`, the header's markers, which repository the popup lists (the pane it was
// opened for, the focused pane, the active space) and where the header opens the popup. No
// imports, no I/O, no DOM: everything here is a function of its input, so it runs unchanged in
// Herdr's QuickJS mod runtime and under `node --test` (tests/logic/*.test.mjs).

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
 * For the pane header, which cannot read the shared repository scan of the Files/Changes panels.
 * The flags before the subcommand matter: a plain `git status` rewrites `.git/index`, which
 * would re-trigger the folder watch on `.git` and loop; this leaves `.git` untouched.
 */
export const STATUS_PORCELAIN_ARGS = Object.freeze(["--no-optional-locks", "-c", "core.fsmonitor=false", "status", "--porcelain"]);

/**
 * `git -c credential.interactive=false fetch --all --prune --no-tags`, for the popup's fetch
 * button. Every remote at once — the list shows more than origin; `--prune` drops branches
 * deleted on the remote, so the list says what exists; `--no-tags` spares the download of tags
 * the list never reads. `credential.interactive=false` turns a credential prompt (a private
 * remote, no stored credentials) into a quick refusal instead of a silent wait for input that
 * will never come — exec has no environment to set GIT_TERMINAL_PROMPT through. A repository
 * without remotes fetches nothing and exits 0.
 */
export const FETCH_ARGS = Object.freeze(["-c", "credential.interactive=false", "fetch", "--all", "--prune", "--no-tags"]);

/**
 * How long a fetch may take: a first fetch of a large remote outruns exec's 30 s default.
 * Explicit on every fetch, within the 10 min cap; the button's spinner runs meanwhile.
 */
export const FETCH_TIMEOUT_MS = 60000;

// What the pane header and the branches popup must agree on. The popup's view and the header's
// helper both import these, so they cannot drift; mod.json declares the same size for `mod.open`.

/** The branches popup's size in px, as the header's `openOverlay` and mod.json's `overlay` give it. */
export const POPUP = Object.freeze({ width: 360, height: 320 });

/**
 * How long `git switch` may take: a large checkout (many files, a slow disk) runs past exec's
 * 30 s default. Explicit on every switch, under the 10 min cap.
 */
export const SWITCH_TIMEOUT_MS = 120000;

/**
 * The shared-state key the popup writes after its own switch (a timestamp), so every pane header
 * re-reads at once instead of waiting for the `.git` watch or the fallback poll. Shared state is
 * persisted, so it holds a number, never data.
 */
export const CHANGED_KEY = "branch-switch.changed";

// Which repository the popup lists

/**
 * Where a space is now: the live folder of its first terminal that has one; undefined when no
 * terminal of the space has one. The popup's last resort when nobody named a pane and no pane has
 * the keyboard (popupTarget). Not `space.folder`: the folder the space was made in is not where a
 * terminal is now, and until a terminal with a folder exists there is nothing to ask git about.
 *
 * `ps` is `panes()`, read once by the caller (each read copies every pane). A pane without a
 * folder (a mod pane) is skipped; only panes in the space's own tabs count.
 *
 * @param {object|null|undefined} space   the space (spaces()[i]); null/undefined gives undefined
 * @param {object[]} ps                   panes()
 * @returns {string|undefined}            the folder to ask git about; undefined when there is none
 * @example
 * const cwd = place(spaces().find((s) => s.active), panes()) || null;
 */
export function place(space, ps) {
  if (!space) return undefined;
  const tabs = new Set((space.tabs ?? []).map((c) => c.id));
  return ps.find((p) => tabs.has(p.tab) && p.cwd)?.cwd;
}

/**
 * Which repository the popup lists, as `{ cwd, how, machine }`: the pane it was opened for (the
 * header passes its pane), else the pane that has the keyboard, else the active space's first
 * terminal (place). `how` says which: "pane", "focused" or "space". `machine` is the machine of
 * the space the chosen pane or the space itself lives on (null: this computer), for the popup to
 * say it does not switch there. null when there is nothing to ask git about.
 *
 * A named pane that is gone or has no folder (a mod pane) is skipped like any other pane without
 * one, and the next rule applies.
 *
 * @param {{ pane?: string|null, ps?: object[], ss?: object[] }} [options]   pane: props().pane;
 *   ps: panes(); ss: spaces()
 * @returns {{ cwd: string, how: "pane"|"focused"|"space", machine: string|null }|null}
 * @example
 * const target = popupTarget({ pane: props().pane, ps: panes(), ss: spaces() });
 * if (target?.machine) unsupported();
 */
export function popupTarget({ pane, ps = [], ss = [] } = {}) {
  const named = pane ? ps.find((p) => p.pane === pane) : undefined;
  const chosen = (named?.cwd && named) || ps.find((p) => p.focused && p.cwd);
  if (chosen) {
    const owner = ss.find((s) => (s.tabs ?? []).some((tab) => tab.id === chosen.tab));
    return { cwd: chosen.cwd, how: chosen === named ? "pane" : "focused", machine: owner?.machine ?? null };
  }
  const active = ss.find((s) => s.active);
  const cwd = place(active, ps);
  return cwd ? { cwd, how: "space", machine: active?.machine ?? null } : null;
}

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
 * or null when neither said anything (not a git repository: the header stays stock). The exit codes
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

/**
 * The row ↑ or ↓ moves the highlight to: one row down (`delta` 1) or up (`delta` -1), wrapping
 * around at both ends. A list without rows gives 0, which the view reads as "nothing to
 * highlight" (`x % 0` would give NaN); an index that no longer is in the list still lands in it.
 *
 * @param {number} at      the highlighted row's index now
 * @param {number} delta   1 (down) or -1 (up)
 * @param {number} count   how many rows the list has
 * @returns {number}
 * @example
 * this.at = moveSelection(this.at, 1, rows.length);
 */
export function moveSelection(at, delta, count) {
  if (!(count > 0)) return 0;
  return ((at ?? 0) + delta + count) % count;
}

/**
 * The highlight after the list changed length (a filter that hid rows): the same index while it
 * is still on a row, else the last row; a negative index becomes the first row. An empty list
 * gives 0.
 *
 * @param {number} at
 * @param {number} count
 * @returns {number}
 * @example
 * this.at = clampSelection(this.at, rows.length);
 */
export function clampSelection(at, count) {
  if (!(count > 0)) return 0;
  return Math.min(Math.max(at ?? 0, 0), count - 1);
}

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

// The popup's list height

/** One row of the list, as `row()` draws it: `.h(28)`. */
export const ROW_HEIGHT = 28;

/** One group header, as `header()` draws it: `.pt(6).pb(2)` around an 11px text line. */
export const HEADER_HEIGHT = 24;

/** The one placeholder line ("Loading…", "No branches."): `.px(10).py(6)` around a 13px text line. */
export const EMPTY_HEIGHT = 30;

/**
 * The popup's chrome around its list: the root's `p(12)` above and below, the title row (a 13px
 * text line) and the input row (`h(36)`), with the root's `gap(8)` between the three.
 */
export const LIST_CHROME = 12 * 2 + 18 + 8 + 36 + 8; // 94

/**
 * The most the list itself may be: POPUP.height minus the chrome, so a full list keeps the whole
 * popup near POPUP.height. The popup's surface is as tall as its content — for a `popup` no size
 * is promised (the `window` kind's "as big as its content unless width/height" is not said of it,
 * and on 0.1.18 the declared height does not stretch it) — so the view gives every part its own
 * height, the list included.
 */
export const LIST_CAP = POPUP.height - LIST_CHROME;

/**
 * The height the branches popup's list container gets: every visible row and every group header
 * the list draws — the current branch's section draws none, its mark is on the row — capped at
 * LIST_CAP, so a long list scrolls instead of growing the popup over the screen. An empty list
 * (still loading, nothing found, no repository) is the height of its one placeholder line, so
 * the popup hugs its content the way short lists do.
 *
 * @param {BranchRow[]} rows   the filtered rows (filterBranches), in list order
 * @returns {number}            pixels for the list container's `.h(...)`
 * @example
 * .h(listHeight(rows))
 */
export function listHeight(rows) {
  if (!rows.length) return Math.min(LIST_CAP, EMPTY_HEIGHT);
  const headers = groupBranches(rows).filter((section) => section.key !== "current").length;
  return Math.min(LIST_CAP, rows.length * ROW_HEIGHT + headers * HEADER_HEIGHT);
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

// Where the pane header opens the popup

/** Between the popup and the header it hangs from, so the header stays readable. */
export const POPUP_GAP = 6;

/**
 * The top-left corner for `openOverlay({ at })` of the popup (`width` × `height` px) hanging from
 * the box of the branch name in a pane header, in window pixels. A header at the top of its pane
 * opens the popup below itself, over the terminal, where the room is (above it is only the tab
 * row); one at the bottom opens it above itself. When the popup would not fit on that side of
 * the window it opens on the other; when it fits nowhere it is clamped to the window's top. The
 * left edge is the box's, kept far enough from the window's right edge for the whole popup;
 * never left of the window. Without a `viewport` (its size unknown) nothing is clamped but the
 * top and left edges, and whether Herdr clamps overlays itself is left to it.
 *
 * @param {{ x: number, y: number, width?: number, height?: number }} box   eventBox(e): the
 *   branch name's own box in the window
 * @param {{ width?: number, height?: number, gap?: number, viewport?: { width: number, height: number }|null, headerAt?: "top"|"bottom" }} [options]
 *   viewport: the drawable area (globalThis.window.viewport_size()); headerAt: the pane frame's
 *   `header.position`, "top" by default
 * @returns {{ x: number, y: number }}
 * @example
 * openOverlay({ mod: "branches", kind: "popup", at: popupAnchor(eventBox(e), { viewport, headerAt }), width: POPUP.width, height: POPUP.height });
 */
export function popupAnchor(box, { width = POPUP.width, height = POPUP.height, gap = POPUP_GAP, viewport = null, headerAt = "top" } = {}) {
  const room = viewport?.width;
  const x = room ? Math.min(Math.max(0, Math.round(box.x)), Math.max(0, Math.round(room - width))) : Math.max(0, Math.round(box.x));
  const below = box.y + (box.height ?? 0) + gap;
  const above = box.y - height - gap;
  const fitsBelow = !viewport || below + height <= viewport.height;
  const fitsAbove = !viewport || above >= 0;
  let y;
  if (headerAt === "bottom") y = fitsAbove ? Math.max(0, above) : below;
  else y = fitsBelow ? below : Math.max(0, above);
  return { x, y: Math.round(y) };
}

/**
 * Where in the window the clicked element is, from the mouse event that pressed it: its own box
 * (`e.bounds`: top-left corner, width and height) when it has been painted; a zero-size box at
 * the pointer's window position (`e.position`) otherwise; null when the event tells neither, and
 * the view opens the popup at the pointer instead. Event positions and `at` are the same window
 * pixels (the win98 menu passes `e.bounds` straight into `at`).
 *
 * @param {{ position?: { x: number, y: number }, bounds?: { x: number, y: number, width?: number, height?: number } }|null|undefined} e   a MouseButtonEvent
 * @returns {{ x: number, y: number, width: number, height: number }|null}
 * @example
 * const box = eventBox(e);
 * openOverlay({ mod: "branches", kind: "popup", at: box ? popupAnchor(box, { viewport }) : "pointer", width: POPUP.width, height: POPUP.height });
 */
export function eventBox(e) {
  const b = e?.bounds ?? e?.position ?? null;
  if (!b) return null;
  return { x: b.x, y: b.y, width: b.width ?? 0, height: b.height ?? 0 };
}

// Failures

/**
 * What a failed git command said, for the view to show: one paragraph (the lines trimmed and
 * joined with a space, blank lines dropped), cut to at most `max` characters, an ellipsis as
 * the last one when it was longer. git says the reason first and the details after, so keeping
 * the start keeps what matters. Nothing said gives "".
 *
 * @param {string|null|undefined} text   a failed command's stderr
 * @param {number} [max=300]             the most characters the result has
 * @returns {string}
 * @example
 * this.error = clipError(r.stderr);   // "fatal: a branch named 'dev' already exists"
 */
export function clipError(text, max = 300) {
  const paragraph = (text ?? "")
    .split(/\r?\n/)
    .map((line) => line.trim())
    .filter(Boolean)
    .join(" ");
  if (paragraph.length <= max) return paragraph;
  return paragraph.slice(0, Math.max(0, max - 1)) + "…";
}

/**
 * Whether a failed git result is git's own "this folder is not in a repository" — the one
 * failure that means "nothing to show here" rather than "git could not answer" (a repository it
 * refuses to read, a folder that is gone). The test the stock `spaces` sidebar makes.
 *
 * @param {{ code: number, stderr: string }|null|undefined} result   an ExecResult
 * @returns {boolean}
 * @example
 * if (r.code !== 0 && isNotRepository(r)) hide(); else if (r.code !== 0) askAgainLater();
 */
export function isNotRepository(result) {
  return Boolean(result && result.code !== 0 && /not a git repository/i.test(result.stderr ?? ""));
}
