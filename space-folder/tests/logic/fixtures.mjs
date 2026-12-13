// Shared inputs for the logic tests. Plain data in the public shapes of logic.js, so a test
// reads as "this focused space, this chosen folder" without a fixture generator hiding anything.
//
// Not named *.test.mjs on purpose: the runner's glob must not pick it up.

/** A space as spaces() lists it: the focused one on this computer (machine null, as herdr.d.ts says). */
export function local() {
  return { id: "s1", name: "proj", folder: "/Users/me/proj", machine: null, active: true };
}

/**
 * A space as spaces() lists it: the focused one on the remote machine `name`
 * (SpaceInfo.machine: "The machine it lives on (hc machine ls), null for this one").
 */
export function remote(name = "server") {
  return { id: "s2", name: "server · proj", folder: "/home/me/proj", machine: name, active: true };
}
