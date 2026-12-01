// hotkeyText: the bound hotkey as the branch label's tooltip shows it ("Switch branch (⇧⌘G)").
// The stock formatters (workspace-status hint(), new-menu shortcut()) spell modifiers ⌘⌃⇧⌥ on
// macOS and Ctrl/Alt/Shift/Super elsewhere; here they always come in Apple's order (⌃ ⌥ ⇧ ⌘,
// as the Finder's own ⇧⌘G), and `cmd` is what keys.json says it is: the platform modifier,
// which is Super outside a Mac.
import { test, describe } from "node:test";
import assert from "node:assert/strict";
import { hotkeyText, tooltipWith } from "../../mods/branches/logic.js";

describe("hotkeyText", () => {
  test("macOS: the modifier glyphs in Apple's order, then the key in upper case", () => {
    assert.equal(hotkeyText("cmd-shift-g", "macos"), "⇧⌘G");
    assert.equal(hotkeyText("cmd-p", "macos"), "⌘P");
    assert.equal(hotkeyText("ctrl-alt-shift-escape", "macos"), "⌃⌥⇧Esc");
  });

  test("other platforms, and no platform at all (a check has no window): spelled out with +; cmd is the platform modifier (Super)", () => {
    assert.equal(hotkeyText("cmd-shift-g", "linux"), "Shift+Super+G");
    assert.equal(hotkeyText("cmd-shift-g", "windows"), "Shift+Super+G");
    assert.equal(hotkeyText("cmd-shift-g", undefined), "Shift+Super+G");
  });

  test("modifiers come out in one fixed order whatever order the binding spells them", () => {
    assert.equal(hotkeyText("shift-cmd-g", "macos"), "⇧⌘G");
    assert.equal(hotkeyText("shift-cmd-g", "linux"), "Shift+Super+G");
  });

  test("the aliases keys.json allows: secondary (the platform modifier: ⌘ on a Mac, Ctrl elsewhere), super and win (cmd)", () => {
    assert.equal(hotkeyText("secondary-shift-g", "macos"), "⇧⌘G");
    assert.equal(hotkeyText("secondary-shift-g", "linux"), "Ctrl+Shift+G");
    assert.equal(hotkeyText("super-g", "linux"), "Super+G");
    assert.equal(hotkeyText("win-g", "windows"), "Super+G");
  });

  test("an upper-case key means shift", () => {
    assert.equal(hotkeyText("cmd-G", "macos"), "⇧⌘G");
  });

  test("a binding whose key is the dash itself (cmd-shift--)", () => {
    assert.equal(hotkeyText("cmd-shift--", "macos"), "⇧⌘-");
  });

  test("a key with a name, not a letter: capitalised like the stock does (Tab), Escape shortened as menus show it", () => {
    assert.equal(hotkeyText("cmd-shift-t", "macos"), "⇧⌘T");
    assert.equal(hotkeyText("alt-tab", "linux"), "Alt+Tab");
    assert.equal(hotkeyText("escape", "macos"), "Esc");
    assert.equal(hotkeyText("pagedown", "macos"), "Pagedown");
  });

  test("a sequence of strokes joins them with a space", () => {
    assert.equal(hotkeyText("ctrl-k ctrl-s", "linux"), "Ctrl+K Ctrl+S");
  });

  test("no binding: nothing, so the tooltip stays plain", () => {
    assert.equal(hotkeyText("", "macos"), "");
    assert.equal(hotkeyText("   ", "macos"), "");
    assert.equal(hotkeyText(undefined, "macos"), "");
    assert.equal(hotkeyText(null, "macos"), "");
  });
});

describe("tooltipWith", () => {
  test("the hotkey in brackets when there is one", () => {
    assert.equal(tooltipWith("Switch branch", "⇧⌘G"), "Switch branch (⇧⌘G)");
  });

  test("the plain text when the hotkey is unbound", () => {
    assert.equal(tooltipWith("Switch branch", ""), "Switch branch");
    assert.equal(tooltipWith("Switch branch", undefined), "Switch branch");
  });
});
