// Pure decisions for the new-space flow of the `space-folder` plugin: which flow the focused
// space's machine allows — the OS folder picker (`pickFolder` is this machine only) or the plain
// stock command — and the arguments the stock `space.new` command is run with once a folder is
// chosen, plus the picker's confirm-button text. No imports, no I/O, no DOM: everything here is
// a function of its input, so it runs unchanged in Herdr's QuickJS mod runtime and under
// `node --test` (tests/logic/*.test.mjs). The entry points that consult it live in
// space-folder.js, imported by the patched clone of either sidebar renderer (the standalone
// `spaces` mod or `sheet-side`); later versions of this plugin give the other creation entry
// points the same decisions.

/** The folder picker's confirm-button text (`pickFolder({ prompt })`): the button names what happens next. */
export const PICKER_PROMPT = "Create space";

/**
 * The new-space flow of an entry point for the focused space: `"pick"` when the OS folder picker
 * may open — `pickFolder` works on this machine only, and the focused space's `machine` is null
 * there — or `"plain"` when the space lives on a remote machine: today's behavior, the plain
 * stock command with no dialog, so remote space creation never breaks. The focused space is
 * `spaces().find((s) => s.active)`; no focused space is not remote either, so the picker flow
 * applies. An empty machine string reads as this computer (the machine *argument*'s spelling of
 * it), never as a remote.
 *
 * @param {object|null|undefined} space   the focused space (spaces().find((s) => s.active))
 * @returns {"pick"|"plain"}              "pick": ask for a folder; "plain": the stock command as-is
 * @example
 * if (newSpaceFlow(spaces().find((s) => s.active)) === "plain") run("space.new");
 */
export function newSpaceFlow(space) {
  return space?.machine ? "plain" : "pick";
}

/**
 * The arguments of the stock `space.new` command for a folder the person chose: exactly
 * `{ folder }` — the space's terminals start there and its Files panel shows it, while every
 * other argument stays default, exactly as the stock "+": the name stays unset (the space names
 * itself after its repo, else its folder, "~" at home), the machine stays default (the focused
 * space's machine for keys and clicks), and focus stays default (the new space is shown and
 * focused at once). A cancelled picker (null, undefined or an empty folder) gives null: the
 * caller runs no command, so cancelling creates nothing.
 *
 * @param {string|null|undefined} folder   what pickFolder resolved with
 * @returns {{ folder: string }|null}      ready for `run("space.new", args)`; null: run nothing
 * @example
 * const args = newSpaceArgs(folder);
 * if (args) run("space.new", args);
 */
export function newSpaceArgs(folder) {
  return folder ? { folder } : null;
}
