// The handler-order hint (user story 11): when the shown layout's link_handlers puts another
// mod ahead of link-to-editor, the handler shows a hint once per app run and the installer prints
// the same sentence at the end of install — orderHint() is the single place the wording lives, so
// the two never drift. Pinned here: null when the mod stands first, when the array is missing,
// empty, or not an array; the sentence naming every mod ahead of it otherwise — including the
// installer's case, where link-to-editor is not in the array yet and every entry is ahead of it.
import { test, describe } from "node:test";
import assert from "node:assert/strict";
import { orderHint } from "../../mods/link-to-editor/logic.js";

const MOD = "link-to-editor";

describe("orderHint", () => {
  test("null when the mod is first — nothing stands ahead of it", () => {
    assert.equal(orderHint([MOD, "editor-links"], MOD), null);
    assert.equal(orderHint([MOD], MOD), null);
  });

  test("null without an array — a layout without link_handlers, or none shown", () => {
    assert.equal(orderHint(null, MOD), null);
    assert.equal(orderHint(undefined, MOD), null);
    assert.equal(orderHint([], MOD), null);
    assert.equal(orderHint("editor-links", MOD), null);
  });

  test("the sentence after one mod, naming it twice as the subject of both clauses", () => {
    assert.equal(
      orderHint(["editor-links", MOD], MOD),
      "link_handlers puts editor-links ahead of link-to-editor in this layout: file links reach " +
      "editor-links first, and link-to-editor sees a click only when editor-links passes.",
    );
  });

  test("the sentence after several mods, all of them named, in layout order", () => {
    assert.equal(
      orderHint(["editor-links", "files-open-with", MOD], MOD),
      "link_handlers puts editor-links, files-open-with ahead of link-to-editor in this layout: " +
      "file links reach editor-links, files-open-with first, and link-to-editor sees a click " +
      "only when editor-links, files-open-with pass.",
    );
  });

  test("the installer runs before Herdr has listed the mod: every entry counts as ahead of it", () => {
    assert.equal(
      orderHint(["editor-links"], MOD),
      "link_handlers puts editor-links ahead of link-to-editor in this layout: file links reach " +
      "editor-links first, and link-to-editor sees a click only when editor-links passes.",
    );
    assert.equal(orderHint([], MOD), null);
  });
});
