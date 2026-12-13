// The cmd-n flow of the space-folder plugin: the overlay `mod.open` opens when the chord is
// pressed (the installer binds cmd-n to "mod.open:space-folder" in keys.json). It runs exactly
// the same flow as the patched "+" of the spaces sidebar — the machine guard, the OS folder
// picker with the "Create space" confirm button, the stock space.new command with the chosen
// folder, nothing at all on a cancel — and then closes itself, whatever the outcome was. The
// flow lives in space-folder.js and the decisions in logic.js, both also shipped into the
// sidebar clone, so the hotkey and the "+" cannot drift apart.
//
// `pickFolder` opens the system's dialog, which is modal for the whole machine: this overlay
// stays open underneath it for as long as the flow runs (its render is an empty surface), and
// closes once the choice — or the cancel — is complete.

import { View, div } from "gpui-kit";
import { checking, closeOverlay, props } from "herdr";
import { newSpace } from "./space-folder.js";

export default class NewSpace extends View {
  init(_props, cx) {
    // `herdr-app check` renders the view for real, init included: never open the OS picker there.
    if (checking()) return;
    // No top-level await in a mod (Herdr's rule); cx.spawn owns the asynchronous flow, and the
    // overlay closes itself when the promise resolves — after the command ran, or after a cancel.
    cx.spawn(async (_cx) => {
      await newSpace();
      closeOverlay(props().overlay);
    });
  }

  render(_cx) {
    return div().size_full(); // the system dialog carries the UI; this surface lives for a moment
  }
}
