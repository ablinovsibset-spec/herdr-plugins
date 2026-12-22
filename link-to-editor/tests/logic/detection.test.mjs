// The detection and choice decisions: the presets found, in their preference order (spec #32's
// table), and the one to use — the pinned preset when it is found, else the first found, else
// none. Pinned here: order survives a scrambled probe order; an app-only find of a preset that
// can open without a position counts as found; ids the presets don't know are ignored.
import { test, describe } from "node:test";
import assert from "node:assert/strict";
import { detect, pick } from "../../mods/link-to-editor/logic.js";
import { probe } from "./fixtures.mjs";

describe("detect", () => {
  test("the found presets come out in preference order, whatever order the probes came in", () => {
    assert.deepEqual(detect([probe("idea"), probe("zed"), probe("vscode")]).map((e) => e.id),
      ["zed", "vscode", "idea"]);
  });

  test("not-found presets leave no entry", () => {
    assert.deepEqual(detect([probe("zed", { app: false, launcher: false }), probe("idea")])
      .map((e) => e.id), ["idea"]);
  });

  test("an app-only find counts when the preset can open without a position", () => {
    const found = detect([probe("idea", { app: true, launcher: false })]);
    assert.deepEqual(found.map((e) => e.id), ["idea"]);
    assert.equal(found[0].launcher, false);
  });

  test("a launcher-only find counts too", () => {
    assert.deepEqual(detect([probe("zed", { app: false, launcher: true })]).map((e) => e.id),
      ["zed"]);
  });

  test("the launcher path a bundle probe resolved travels in the found entry", () => {
    const found = detect([probe("vscode", {
      launcherPath: "/Applications/Visual Studio Code.app/Contents/Resources/app/bin/code",
    })]);
    assert.equal(found[0].launcherPath,
      "/Applications/Visual Studio Code.app/Contents/Resources/app/bin/code");
  });

  test("a found entry without a resolved launcher path — a command find, an older cache — carries none", () => {
    assert.equal(detect([probe("zed")])[0].launcherPath, undefined);
  });

  test("a launcher path without a found launcher is not carried — the app-only find has no argv", () => {
    const found = detect([probe("vscode", { app: true, launcher: false, launcherPath: "/nope" })]);
    assert.equal(found[0].launcher, false);
    assert.equal(found[0].launcherPath, undefined);
  });

  test("ids no preset knows are ignored; nothing found gives an empty list", () => {
    assert.deepEqual(detect([probe("notepad")]), []);
    assert.deepEqual(detect([]), []);
  });
});

describe("pick", () => {
  const found = () => detect([probe("idea"), probe("zed"), probe("vscode")]);

  test("the pinned preset wins when it is found, out of order or not", () => {
    assert.equal(pick("idea", found()).id, "idea");
    assert.equal(pick("vscode", found()).id, "vscode");
  });

  test("a pinned preset that is not found falls back to the first found", () => {
    assert.equal(pick("openide-pro", found()).id, "zed");
  });

  test("nothing pinned takes the first found — both OpenIDE editions give Pro", () => {
    const both = detect([probe("openide"), probe("openide-pro")]);
    assert.equal(pick(null, both).id, "openide-pro");
    assert.equal(pick(undefined, both).id, "openide-pro");
  });

  test("nothing found gives none", () => {
    assert.equal(pick(null, []), null);
    assert.equal(pick("zed", []), null);
  });

  test("the custom editor is its own pick, whatever was found", () => {
    assert.deepEqual(pick("custom", found()), { custom: true });
    assert.deepEqual(pick("custom", []), { custom: true });
  });
});
