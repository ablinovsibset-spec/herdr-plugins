// Pure decisions for the new-space flow of the `space-folder` plugin: which flow the focused
// space's machine allows — the OS folder picker (`pickFolder` is this machine only) or the plain
// stock command — the arguments the stock `space.new` command is run with once a folder is
// chosen, the picker's confirm-button text, and the cmd-n key decision (whether the chord may be
// bound to this plugin's overlay). No imports, no I/O, no DOM: everything here is a function of
// its input, so it runs unchanged in Herdr's QuickJS mod runtime and under `node --test`
// (tests/logic/*.test.mjs). The entry points that consult it live in space-folder.js (imported by
// the patched clone of either sidebar renderer — the standalone `spaces` mod or `sheet-side`) and
// in the plugin's own overlay mod (mods/space-folder);
// the installer mirrors the key decision when it edits keys.json.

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

/** The chord the plugin binds its new-space overlay to: the stock "new space" hotkey. */
export const KEY_CHORD = "cmd-n";

/** The application's own binding for the chord: the stock new-space command (the app's default keymap). */
export const STOCK_KEY_ACTION = "space.new";

/** What the plugin binds the chord to instead: its own overlay mod, which asks the folder and runs the stock command. */
export const OVERLAY_KEY_ACTION = "mod.open:space-folder";

/**
 * The cmd-n decision: whether the plugin may bind the chord to its overlay. The input is every
 * binding the chord has in keys.json — one per section that binds it, in file order, because a
 * binding in a more specific section shadows a broader one and the first line alone never tells
 * the whole truth (a lone binding may be passed bare, the one-line case). The plugin may bind the
 * chord — and does — only when it can prove the chord free in the stock sense: no binding at all
 * (the app reports it as unbound then — there is no hidden default behind the file) or exactly one
 * binding, and that one the stock command (the application default). This is the plugin's
 * deliberate, documented deviation from the "only write free chords" rule the branch-switch
 * installer follows: cmd-n is THE new-space hotkey, and parity with the patched "+" is worth
 * taking it over. Anything else is left alone, with a warning naming what is there, so muscle
 * memory is never silently changed: a custom action, whatever form (the object form counts as a
 * hand edit even when it spells the stock command), or several bindings, whatever they are — even
 * all stock (the app writes exactly one cmd-n line) or including this plugin's own overlay action
 * (a shadowing binding would override it in its section; a multi-bound chord is a hand
 * arrangement the rule refuses to touch). `previous` is what uninstall restores exactly: the
 * binding as it was, or null when the chord was absent — meaningful only when overriding.
 *
 * @param {Array<string|object>|string|object|null|undefined} bindings   every value the chord is
 *        bound to across the sections of keys.json, in file order; a lone binding may be passed
 *        bare; null/undefined or an empty list when the chord is absent
 * @returns {{ override: boolean, previous: string|null }}  override: write OVERLAY_KEY_ACTION;
 *           previous: what was there (null: the chord was absent) — meaningful only when overriding
 * @example
 * const plan = cmdNKeyDecision(keys_cmd_n_lines);
 * if (plan.override) bindKey(KEY_CHORD, OVERLAY_KEY_ACTION, plan.previous);
 * else warn(`${KEY_CHORD} is bound to ${keys_cmd_n_lines}: left alone`);
 */
export function cmdNKeyDecision(bindings) {
  if (bindings === undefined || bindings === null) return { override: true, previous: null };
  const list = Array.isArray(bindings) ? bindings : [bindings];
  if (list.length === 0) return { override: true, previous: null };
  if (list.length === 1 && list[0] === STOCK_KEY_ACTION) return { override: true, previous: STOCK_KEY_ACTION };
  return { override: false, previous: null };
}
