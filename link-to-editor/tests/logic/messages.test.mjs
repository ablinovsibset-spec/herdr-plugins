// The handler's sentences: what a toast says when the launch fails (the editor's own words,
// control characters stripped, one line, capped) and when only the app was found (the hint to
// install the launcher). Both come out of logic.js so a test pins the exact wording the click
// sees — the handler only carries them to `notify`.
import { test, describe } from "node:test";
import assert from "node:assert/strict";
import { clipMessage, launcherHint } from "../../mods/link-to-editor/logic.js";

describe("clipMessage", () => {
  test("one clean line passes through", () => {
    assert.equal(clipMessage("fatal: not a git repository"), "fatal: not a git repository");
  });

  test("several lines become one, blank ones dropped", () => {
    assert.equal(clipMessage("first\n\nsecond\n"), "first second");
  });

  test("control characters go — tabs, carriage returns, the rest", () => {
    assert.equal(clipMessage("a\tb\rc"), "a b c");
    assert.equal(clipMessage("progress\r50%\rdone"), "progress 50% done");
    assert.equal(clipMessage("bell\u0007!null\u0000"), "bell !null");
  });

  test("an escape sequence is stripped whole — no bracket morsels left", () => {
    assert.equal(clipMessage("\u001b[31mboom\u001b[0m"), "boom");
    assert.equal(clipMessage("\u001b[1;33mwarn\u001b[m rest"), "warn rest");
  });

  test("long output is capped with an ellipsis", () => {
    const long = "x".repeat(400);
    const clipped = clipMessage(long);
    assert.equal(clipped.length, 300);
    assert.equal(clipped.endsWith("…"), true);
    assert.equal(clipped.startsWith("x".repeat(299)), true);
  });

  test("a capped message carries no control characters either", () => {
    const clipped = clipMessage("ab\tc".repeat(200));
    assert.equal(clipped.length, 300);
    assert.equal(clipped.endsWith("…"), true);
    assert.equal(/\t|\r/.test(clipped), false);
  });

  test("nothing said comes back as nothing — the caller picks its fallback", () => {
    assert.equal(clipMessage(""), "");
    assert.equal(clipMessage("\n \n"), "");
    assert.equal(clipMessage(null), "");
    assert.equal(clipMessage(undefined), "");
  });
});

describe("launcherHint", () => {
  test("the sentence names the editor and what is missing", () => {
    assert.equal(
      launcherHint("OpenIDE Pro"),
      "OpenIDE Pro was found without its command-line launcher — the file opens without a line; " +
      "install the launcher to open files at the line.",
    );
  });

  test("a label with spaces and punctuation rides as given", () => {
    assert.equal(launcherHint("VS Code").startsWith("VS Code was found without"), true);
  });
});
