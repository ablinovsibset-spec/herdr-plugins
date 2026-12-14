// One git reader per worktree, shared by every copy of the pane header that shows that worktree.
// The header mod runs one copy per pane, so two panes in one repository would otherwise each scan
// the worktree for the `*` marker, each watch the same git folder, each ask where HEAD is. What is
// shared lives in this module (module code runs once and is shared by copies, as the stock Files
// and Changes panels share their scan): the last read of a worktree, the read in flight and when
// the last one finished. What is not shared: every copy keeps its own watch and its own poll (host
// tasks belong to copies, and one copy closing must take nothing from the others); they only ask
// here, and the asking is what gets coalesced. What is pure (the argument lists, the parsers) is
// logic.js's; the commands are repo.js's.

import { readHead, readDirty } from "./repo.js";

/** How long a read that just finished satisfies a poll's request. A watch batch or the popup's
 *  ping always reads: they know something changed. */
const FRESH_MS = 5000;

/** Every reader at work, by worktree root. A reader nobody shows is forgotten (detach). */
const readers = new Map();

function readerFor(repo) {
  let reader = readers.get(repo.top);
  if (!reader) {
    reader = {
      top: repo.top,
      common: repo.common, // the git folder to watch (a linked worktree's is the main checkout's .git)
      views: new Set(), // the header copies showing this worktree
      info: undefined, // undefined: not read yet, or git could not be asked; null: no repository, or
      // nothing to show; else { top, common, head, counts, dirty } (readHead, readDirty)
      reading: null, // the read in flight (a promise), shared by every copy asking meanwhile
      task: null, // that read's task: it belongs to the copy whose host ran it
      again: false, // a watch batch landed during the read: once more after it
      readAt: 0, // when the last read finished
    };
    readers.set(repo.top, reader);
  }
  return reader;
}

/**
 * VIEW reads the worktree of REPO (resolveRepo's `{ top, common }`) from now on. Returns the
 * worktree's shared reader; its `info` is what the header draws.
 *
 * @param {object} view   the header's helper (PaneBranch)
 * @param {{ top: string, common: string }} repo
 */
export function attach(view, repo) {
  const reader = readerFor(repo);
  reader.views.add(view);
  return reader;
}

/**
 * VIEW is gone (its pane closed) or shows another place: it no longer reads READER. A reader
 * nobody shows is forgotten, with what it read.
 *
 * @param {object} view
 * @param {object|null} [reader]   what attach returned; null or omitted: nothing to do
 */
export function detach(view, reader) {
  if (!reader) return;
  reader.views.delete(view);
  if (!reader.views.size) readers.delete(reader.top);
}

/**
 * Reads the worktree again — where HEAD is, how far the branch is from its upstream, whether the
 * tree is dirty — and resolves with what it found (the reader's `info`). One read at a time per
 * worktree: a request during a read shares that read (`fresh`: once more after it, for a change
 * that may have landed meanwhile); a poll's request shortly after the last read is satisfied by
 * it. The caller re-renders when the promise resolves.
 *
 * @param {object} reader             what attach returned
 * @param {object} cx                 the caller's context (a timer's, a task's, a render's)
 * @param {{ fresh?: boolean }} [options]   fresh: read even if one just finished
 * @returns {Promise<object|undefined>}
 */
export function look(reader, cx, { fresh = false } = {}) {
  if (reader.reading) {
    // The copy whose task ran the read closed or reloaded while it ran (host tasks belong to
    // copies): its read never lands, so start over from this caller's task.
    const alive = typeof reader.task?.is_done === "function" ? !reader.task.is_done() : true;
    if (alive) {
      if (fresh) reader.again = true;
      return reader.reading;
    }
    reader.reading = null;
    reader.again = false;
  }
  if (!fresh && Date.now() - reader.readAt < FRESH_MS) return Promise.resolve(reader.info);
  // The read runs as a task of the asking copy's host, under the task's own context: that is what
  // a later copy can see the end of (is_done), and what keeps a follow-up read inside a task.
  let settle;
  reader.reading = new Promise((resolve) => { settle = resolve; });
  reader.task = cx.spawn(async (cx) => { settle(await readWorktree(reader, cx)); });
  return reader.reading;
}

async function readWorktree(reader, cx) {
  let info;
  try {
    const [{ head, counts }, dirty] = await Promise.all([readHead(reader.top), readDirty(reader.top).catch(() => null)]);
    // A repository git will not say where HEAD is has nothing to show either.
    info = head ? { top: reader.top, common: reader.common, head, counts, dirty } : null;
  } catch {
    // git could not be asked (not installed, a folder gone, a timeout): what the headers show
    // stays as it is until the next trigger asks again. The header is not where a failure is
    // announced.
    info = undefined;
  }
  reader.readAt = Date.now();
  reader.reading = null;
  reader.task = null;
  reader.info = info;
  // A watch batch landed during the read: once more, so nothing of it is missed.
  if (reader.again) {
    reader.again = false;
    if (reader.views.size) look(reader, cx, { fresh: true });
  }
  return info;
}
