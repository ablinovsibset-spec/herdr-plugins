// The handler's decision table (spec #32), row by row, in the order the spec fixes: pass for
// everything the stock opener or another mod must keep doing, configure when no editor resolved,
// launch with the argv the chosen editor takes. Pinned here: the "herdr" mode passes before
// anything else is looked at; the pass filters run before any editor is resolved; while
// herdr-app check runs nothing is launched; the target is one discriminated object —
// { kind: "argv", argv, editor } when there is a launch line to exec (argv[0] already the
// launcher path detection resolved, when a bundle's launcher was found), { kind: "appOnly",
// editor } when only the app was found and the handler builds the argv itself.
import { test, describe } from "node:test";
import assert from "node:assert/strict";
import { decide } from "../../mods/link-to-editor/logic.js";
import { click, state, detectFound } from "./fixtures.mjs";

describe("decide: the pass rows, in the spec's order", () => {
  test("the \"herdr\" mode passes before anything else is looked at", () => {
    const s = state({ mode: "herdr", setting: "zed", found: detectFound("zed") });
    assert.deepEqual(decide(click({ kind: "url" }), s),
      { action: "pass", reason: "mode-herdr", target: null });
    assert.deepEqual(decide(click(), s),
      { action: "pass", reason: "mode-herdr", target: null });
  });

  test("a link that is not a file passes", () => {
    assert.deepEqual(decide(click({ kind: "url" }), state()),
      { action: "pass", reason: "not-file", target: null });
  });

  test("a link without a path (remote, unresolved, non-UTF-8) passes", () => {
    assert.deepEqual(decide(click({ path: null }), state()),
      { action: "pass", reason: "no-path", target: null });
  });

  test("a file on another machine passes", () => {
    assert.deepEqual(decide(click({ machine: "build-farm" }), state()),
      { action: "pass", reason: "other-machine", target: null });
  });

  test("a folder passes", () => {
    assert.deepEqual(decide(click({ path: "/Users/me/proj" }), state()),
      { action: "pass", reason: "is-folder", target: null });
  });

  test("a known binary extension passes — even before the file is checked for existence", () => {
    assert.deepEqual(decide(click({ path: "/out/nowhere/diagram.png" }), state()),
      { action: "pass", reason: "is-binary", target: null });
  });

  test("a path that does not exist passes", () => {
    assert.deepEqual(decide(click({ path: "/Users/me/proj/src/nope.ts" }), state()),
      { action: "pass", reason: "missing", target: null });
  });

  test("while herdr-app check runs, nothing is launched — even with an editor found", () => {
    const s = state({ checking: true, setting: "zed", found: detectFound("zed") });
    assert.deepEqual(decide(click(), s),
      { action: "pass", reason: "checking", target: null });
  });
});

describe("decide: no editor resolved", () => {
  test("nothing found and nothing pinned asks for the settings", () => {
    assert.deepEqual(decide(click(), state()),
      { action: "configure", reason: "no-editor", target: null });
  });

  test("a custom setting with no command text is no editor either", () => {
    assert.deepEqual(decide(click(), state({ setting: "custom", commandText: null })),
      { action: "configure", reason: "no-editor", target: null });
    assert.deepEqual(decide(click(), state({ setting: "custom", commandText: "   " })),
      { action: "configure", reason: "no-editor", target: null });
  });
});

describe("decide: launch", () => {
  test("the first found editor launches at the line and column", () => {
    const result = decide(click(), state({ found: detectFound("zed") }));
    assert.equal(result.action, "launch");
    assert.equal(result.reason, "editor");
    assert.equal(result.target.kind, "argv");
    assert.equal(result.target.editor.id, "zed");
    assert.deepEqual(result.target.argv, ["zed", "--line", "42:7", "/Users/me/proj/src/app.ts"]);
  });

  test("the pinned editor wins over the found order", () => {
    const s = state({ setting: "vscode", found: detectFound("zed", "vscode") });
    const result = decide(click(), s);
    assert.deepEqual(result.target.argv, ["code", "-g", "/Users/me/proj/src/app.ts:42:7"]);
  });

  test("the launch argv starts with the launcher path detection resolved inside the bundle", () => {
    const s = state({ found: detectFound({ id: "vscode",
      launcherPath: "/Applications/Visual Studio Code.app/Contents/Resources/app/bin/code" }) });
    const result = decide(click(), s);
    assert.deepEqual(result.target.argv,
      ["/Applications/Visual Studio Code.app/Contents/Resources/app/bin/code",
        "-g", "/Users/me/proj/src/app.ts:42:7"]);
  });

  test("a launcher path with a space in it stays one argv[0] (OpenIDE Pro)", () => {
    const s = state({ found: detectFound({ id: "openide-pro",
      launcherPath: "/Applications/OpenIDE Pro.app/Contents/MacOS/openide" }) });
    const result = decide(click(), s);
    assert.deepEqual(result.target.argv,
      ["/Applications/OpenIDE Pro.app/Contents/MacOS/openide",
        "--line", "42", "--column", "7", "/Users/me/proj/src/app.ts"]);
  });

  test("without a resolved launcher path — a command find, an older cache — argv[0] stays the command word", () => {
    const result = decide(click(), state({ found: detectFound("vscode") }));
    assert.equal(result.target.argv[0], "code");
  });

  test("the custom command launches through the grammar", () => {
    const s = state({ setting: "custom", commandText: "subl {path}:{line}:{col}" });
    const result = decide(click(), s);
    assert.equal(result.target.kind, "argv");
    assert.deepEqual(result.target.editor, { custom: true });
    assert.deepEqual(result.target.argv, ["subl", "/Users/me/proj/src/app.ts:42:7"]);
  });

  test("an app-only find launches the app itself: the appOnly target, no argv field", () => {
    const s = state({ found: detectFound({ id: "idea", app: true, launcher: false }) });
    const result = decide(click(), s);
    assert.equal(result.action, "launch");
    assert.equal(result.reason, "editor");
    assert.equal(result.target.kind, "appOnly");
    assert.equal(result.target.editor.id, "idea");
    assert.equal("argv" in result.target, false);
  });

  test("a link without a line launches without a position", () => {
    const result = decide(click({ line: null, col: null }), state({ found: detectFound("zed") }));
    assert.deepEqual(result.target.argv, ["zed", "/Users/me/proj/src/app.ts"]);
  });
});
