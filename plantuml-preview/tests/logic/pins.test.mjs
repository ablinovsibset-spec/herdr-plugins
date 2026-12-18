// The engine pins exist twice, by decision: the installer's bash records (what the download is
// verified against) and the logic module's copy (pinned to the research notes on spec #18, section
// 4, by engine.test.mjs). The installer suite swaps the bash records for fixture values through
// PLANTUML_PINS_FILE, so nothing compared the shipped ones with anything. These tests do: the two
// copies must agree, record for record. The installer is read as text, never sourced.
import { test, describe } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { ENGINE_VERSION, enginePlatform } from "../../mods/my-files/plantuml-preview-logic.js";

const installer = readFileSync(new URL("../../install.sh", import.meta.url), "utf8");

// bashAssignment NAME: the value of the installer's own top-level `NAME=value` line — bare or
// single-quoted — or null when there is none.
function bashAssignment(name) {
  const m = new RegExp(`^${name}=(?:'([^'\\n]*)'|([^\\s#]+))`, "m").exec(installer);
  return m ? (m[1] ?? m[2]) : null;
}

// A platform as the two copies spell it: the logic module's id, and the installer's variable suffix.
const PLATFORMS = [
  ["macos-arm64", "macos_arm64"],
  ["linux-amd64", "linux_amd64"],
  ["linux-arm64", "linux_arm64"],
];

describe("the engine pins of the installer and of the logic module", () => {
  test("one PlantUML release in both", () => {
    assert.equal(bashAssignment("PLANTUML_VERSION"), ENGINE_VERSION);
  });

  test("each supported platform's record agrees: asset, byte size, SHA-256, executable", () => {
    for (const [platform, suffix] of PLATFORMS) {
      const record = bashAssignment(`PIN_${suffix}`);
      assert.ok(record, `install.sh has no PIN_${suffix} record`);
      const [asset, bytes, sha256, executable] = record.split("|");
      const archive = enginePlatform(platform);
      assert.equal(archive.supported, true, `${platform} is supported by the logic module`);
      assert.equal(asset, archive.asset, `${platform}: the asset name`);
      assert.equal(Number(bytes), archive.bytes, `${platform}: the byte size`);
      assert.equal(sha256, archive.sha256, `${platform}: the SHA-256`);
      assert.equal(executable, archive.executable, `${platform}: the executable inside the archive`);
    }
  });

  test("every platform the installer detects is one the logic module has a record for", () => {
    // install.sh looks its record up as PIN_<platform with dashes as underscores>, so a platform
    // id it computes and the logic module does not know would be a pin that exists nowhere.
    const detected = [...installer.matchAll(/ENGINE_PLATFORM=([a-z0-9-]+)"? *;/g)].map((m) => m[1]);
    assert.deepEqual(detected.sort(), PLATFORMS.map(([platform]) => platform).sort());
    for (const platform of detected) assert.equal(enginePlatform(platform).supported, true, platform);
  });
});
