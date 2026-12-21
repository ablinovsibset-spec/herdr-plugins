// Shared inputs for the logic tests. Plain data in the public shapes of presets.js and logic.js,
// so a test reads as "this click, this state" without a fixture generator hiding anything.
//
// Not named *.test.mjs on purpose: the runner's glob must not pick it up.

/** The preset a test talks about, or fails the test up front when the id is a typo. */
export function preset(id) {
  const found = PRESETS.find((p) => p.id === id);
  if (!found) throw new Error(`no preset "${id}"`);
  return found;
}
import { PRESETS } from "../../mods/link-to-editor/presets.js";
