// The decisions the patched "+" of the spaces sidebar consults (and the later entry points of
// this plugin will too): which flow the focused space's machine allows — the OS folder picker or
// the plain stock command — and the arguments that stock `space.new` command is run with once a
// folder is chosen. Pinned here: a local focused space takes the picker; a remote one keeps
// today's behavior; the chosen folder travels alone, every other argument default; a cancelled
// picker runs nothing.
import { test, describe } from "node:test";
import assert from "node:assert/strict";
import { PICKER_PROMPT, newSpaceFlow, newSpaceArgs } from "../../mods/space-folder/logic.js";
import { local, remote } from "./fixtures.mjs";

describe("newSpaceFlow", () => {
  test("a local focused space (machine null) takes the picker flow", () => {
    assert.equal(newSpaceFlow(local()), "pick");
  });

  test("a remote focused space takes the plain stock command — no dialog, exactly as before", () => {
    assert.equal(newSpaceFlow(remote("server")), "plain");
    assert.equal(newSpaceFlow(remote("build farm")), "plain");
  });

  test("no focused space is not remote either: the picker flow", () => {
    assert.equal(newSpaceFlow(null), "pick");
    assert.equal(newSpaceFlow(undefined), "pick");
  });

  test("an empty machine string reads as this computer, not a remote", () => {
    // SpaceInfo.machine is null on this computer; "" is the machine *argument*'s spelling of it.
    // A guard that treated "" as a remote would break every space the app reports that way.
    assert.equal(newSpaceFlow(remote("")), "pick");
  });

  test("the focused space is read, never changed", () => {
    assert.equal(newSpaceFlow(Object.freeze(local())), "pick");
  });
});

describe("newSpaceArgs", () => {
  test("the chosen folder, and nothing else: name, tab, argv, task, machine and focus all stay default", () => {
    // Exactly { folder }: deepEqual against a literal pins that no other argument is present.
    assert.deepEqual(newSpaceArgs("/Users/me/proj"), { folder: "/Users/me/proj" });
  });

  test("a cancelled picker (null) runs no command — cancelling creates nothing", () => {
    assert.equal(newSpaceArgs(null), null);
  });

  test("a missing folder (undefined) runs no command either", () => {
    assert.equal(newSpaceArgs(undefined), null);
  });
});

describe("PICKER_PROMPT", () => {
  test("the picker's confirm button reads \"Create space\"", () => {
    assert.equal(PICKER_PROMPT, "Create space");
  });
});
