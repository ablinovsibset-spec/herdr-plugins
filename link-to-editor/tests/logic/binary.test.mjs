// The known-binary pass row of the decision table (spec #32): a path ending in a known binary
// extension passes — the stock opener keeps it. Pinned here: the boundary of the list —
// representatives across its categories, case-insensitivity, the last extension of a double one,
// and what stays openable: text, config, no extension, dotfiles, no path at all.
import { test, describe } from "node:test";
import assert from "node:assert/strict";
import { isBinaryPath } from "../../mods/link-to-editor/logic.js";

describe("isBinaryPath", () => {
  test("known binary extensions pass — one representative per category", () => {
    for (const name of ["diagram.png", "scan.pdf", "bundle.zip", "clip.mp4", "song.mp3", "font.ttf",
      "store.sqlite", "program.exe", "lib.dylib", "module.wasm", "native.node", "image.icns"]) {
      assert.equal(isBinaryPath(`/a/b/${name}`), true, name);
    }
  });

  test("the extension is matched case-insensitively", () => {
    assert.equal(isBinaryPath("/a/b/photo.PNG"), true);
    assert.equal(isBinaryPath("/a/b/Scan.PDF"), true);
  });

  test("the last extension decides — a double one is still binary", () => {
    assert.equal(isBinaryPath("/a/b/archive.tar.gz"), true);
  });

  test("text and config stay openable", () => {
    for (const name of ["app.ts", "README.md", "package.json", "Makefile", "Cargo.lock", "data.csv", "notes.txt"]) {
      assert.equal(isBinaryPath(`/a/b/${name}`), false, name);
    }
  });

  test("svg stays openable — it is XML text, an editor can show it", () => {
    assert.equal(isBinaryPath("/a/b/icon.svg"), false);
  });

  test("no extension, a dotfile, a trailing slash, no path: no extension to speak of", () => {
    assert.equal(isBinaryPath("/a/b/Makefile"), false);
    assert.equal(isBinaryPath("/a/b/.env"), false);
    assert.equal(isBinaryPath("/a/b/"), false);
    assert.equal(isBinaryPath(""), false);
    assert.equal(isBinaryPath(null), false);
    assert.equal(isBinaryPath(undefined), false);
  });
});
