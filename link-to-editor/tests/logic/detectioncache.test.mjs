// The detection cache the overlay writes and the handler reads (spec #32): the settings keys are
// the spec's four `link-to-editor.*` names, the cache is `{ at, probes }` and it is reused for 30
// minutes — after that the overlay re-probes (the handler keeps serving the last detection at any
// age; a click must not pay for a refresh). Pinned here: the exact key names the spec fixes, the
// TTL, and the freshness rule's edges.
import { test, describe } from "node:test";
import assert from "node:assert/strict";
import {
  MODE_KEY, EDITOR_KEY, COMMAND_KEY, DETECTED_KEY, DETECTION_TTL_MS, detectionFresh,
} from "../../mods/link-to-editor/logic.js";

describe("the settings keys", () => {
  test("the four names the spec fixes", () => {
    assert.equal(MODE_KEY, "link-to-editor.mode");
    assert.equal(EDITOR_KEY, "link-to-editor.editor");
    assert.equal(COMMAND_KEY, "link-to-editor.command");
    assert.equal(DETECTED_KEY, "link-to-editor.detected");
  });
});

describe("detectionFresh", () => {
  const probes = [{ id: "zed", app: true, launcher: true }];
  const cache = (at) => ({ at, probes });

  test("a cache made 29 minutes ago is fresh", () => {
    const now = Date.now();
    assert.equal(detectionFresh(cache(now - 29 * 60 * 1000), now), true);
  });

  test("the cache is reused for 30 minutes — at the TTL it is stale", () => {
    const now = Date.now();
    assert.equal(DETECTION_TTL_MS, 30 * 60 * 1000);
    assert.equal(detectionFresh(cache(now - DETECTION_TTL_MS), now), false);
    assert.equal(detectionFresh(cache(now - DETECTION_TTL_MS - 1), now), false);
    assert.equal(detectionFresh(cache(now - DETECTION_TTL_MS + 1), now), true);
  });

  test("a time in the future is not fresh — no clock may re-detect backwards", () => {
    const now = Date.now();
    assert.equal(detectionFresh(cache(now + 5000), now), false);
  });

  test("a cache without a time or without probes is not fresh", () => {
    const now = Date.now();
    assert.equal(detectionFresh({ at: now }, now), false);
    assert.equal(detectionFresh({ probes }, now), false);
    assert.equal(detectionFresh({ at: "now", probes }, now), false);
    assert.equal(detectionFresh({ at: now, probes: "zed" }, now), false);
  });

  test("no cache at all is not fresh", () => {
    const now = Date.now();
    assert.equal(detectionFresh(null, now), false);
    assert.equal(detectionFresh(undefined, now), false);
    assert.equal(detectionFresh("cache", now), false);
  });
});
