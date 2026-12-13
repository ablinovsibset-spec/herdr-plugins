// The cmd-n key decision (issue #9): the installer overrides the chord only when its current binding
// is the application default or exactly the stock command — and remembers what was there, including
// "was absent" — while anything else (a person's custom binding) is left alone, with a warning.
// Pinned here: the two allowed cases and the boundary around them; the exact spelling of the chord,
// the stock action it replaces and the overlay action it is bound to.
import { test, describe } from "node:test";
import assert from "node:assert/strict";
import { KEY_CHORD, STOCK_KEY_ACTION, OVERLAY_KEY_ACTION, cmdNKeyDecision } from "../../mods/space-folder/logic.js";

describe("cmdNKeyDecision", () => {
  test("a chord absent from keys.json is overridden, and remembered as absent", () => {
    // Herdr ships keys.json with cmd-n in it, but a person may have removed the line: the app
    // reports the chord as unbound then (no hidden default behind the file). The plugin still
    // takes it, and remembers that uninstall must remove the line again, not write a binding.
    assert.deepEqual(cmdNKeyDecision(undefined), { override: true, previous: null });
    assert.deepEqual(cmdNKeyDecision(null), { override: true, previous: null });
  });

  test("the stock command — the application default — is overridden, and remembered", () => {
    // The default keymap binds cmd-n to space.new; overriding it is the deliberate deviation
    // from branch-switch's "only write free chords" rule, documented in the README.
    assert.deepEqual(cmdNKeyDecision("space.new"), { override: true, previous: "space.new" });
  });

  test("another action is a person's binding: left alone, warned, never overridden", () => {
    assert.deepEqual(cmdNKeyDecision("app.settings"), { override: false, previous: null });
    assert.deepEqual(cmdNKeyDecision("mod.open:picker"), { override: false, previous: null });
    assert.deepEqual(cmdNKeyDecision(""), { override: false, previous: null });
  });

  test("the object form is a deliberate hand edit: left alone, even when it spells the stock command", () => {
    // keys.json also allows {"command": ..., "args": ...}. The string "space.new" is what the app
    // itself writes; the object form is always a hand edit, so it reads as custom.
    assert.deepEqual(cmdNKeyDecision({ command: "space.new", args: {} }), { override: false, previous: null });
    assert.deepEqual(cmdNKeyDecision({ command: "app.settings" }), { override: false, previous: null });
  });

  test("the binding is read, never changed", () => {
    assert.deepEqual(cmdNKeyDecision(Object.freeze({ command: "space.new" })), { override: false, previous: null });
    assert.deepEqual(cmdNKeyDecision("space.new"), { override: true, previous: "space.new" });
  });
});

describe("the cmd-n constants", () => {
  test("the chord is cmd-n, the stock action it replaces is space.new, the overlay action is mod.open:space-folder", () => {
    assert.equal(KEY_CHORD, "cmd-n");
    assert.equal(STOCK_KEY_ACTION, "space.new");
    assert.equal(OVERLAY_KEY_ACTION, "mod.open:space-folder");
  });
});
