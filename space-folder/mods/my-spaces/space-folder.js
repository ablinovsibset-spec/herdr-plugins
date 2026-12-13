// The new-space flow of the patched "+" of the spaces sidebar: the whole behavior the
// space-folder plugin adds to a clone of the stock `spaces` mod. The clone's main.js swaps the
// header button's `run("space.new")` for a call of newSpace(); everything else lives here and
// in logic.js next to it, which the installer copies into the clone.
//
// A local focused space opens the OS-native folder picker (confirm button "Create space"); the
// chosen folder becomes the new space's working folder — its terminals start there and its
// Files panel shows it, and the space names itself after its repo or folder, as stock Herdr
// already does — passed to the stock `space.new` command with every other argument default, so
// the space is shown and focused at once, exactly as today. Cancelling the picker creates
// nothing (pickFolder resolves null). A focused space on a remote machine keeps today's
// behavior — the plain stock command, no dialog — because the picker is this machine only.
// Those decisions live in logic.js, so they are testable in Node and shared with the other
// creation entry points later versions of this plugin patch.

import { spaces, run, pickFolder } from "herdr";
import { PICKER_PROMPT, newSpaceArgs, newSpaceFlow } from "./logic.js";

/**
 * The "+" of the "Spaces" header, patched: create a space, asking which folder it lives in when
 * the focused space is on this machine. Called from the clone's click handler, so it runs live
 * only — a `herdr-app check` renders the view but no click ever happens, and nothing is awaited
 * at the top level.
 *
 * @example
 * .on_click(() => newSpace()).child(svg("mods/workspace-chrome/plus.svg").size(14))
 */
export function newSpace() {
  const focused = spaces().find((s) => s.active);
  if (newSpaceFlow(focused) === "plain") {
    run("space.new"); // a remote focused space: exactly today's behavior
    return;
  }
  pickFolder({ prompt: PICKER_PROMPT }).then((folder) => {
    const args = newSpaceArgs(folder);
    if (args) run("space.new", args); // a cancelled picker resolves null: no space is created
  });
}
