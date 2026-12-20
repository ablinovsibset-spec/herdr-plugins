// The engine decisions the glue module consults: which platform gets which pinned download,
// what to run when a render needs the engine, and how the engine is called. The pinned values
// are the research notes on spec #18 (PlantUML 1.2026.10), section 4.
import { test, describe } from "node:test";
import assert from "node:assert/strict";
import { ENGINE_VERSION, enginePlatform, engineLookup, engineArgs } from "../../mods/my-files/plantuml-preview-logic.js";

describe("enginePlatform", () => {
  test("the three supported platforms map to the pinned archives", () => {
    assert.equal(ENGINE_VERSION, "1.2026.10");

    const mac = enginePlatform("macos-arm64");
    assert.equal(mac.supported, true);
    assert.equal(mac.asset, "native-plantuml-macos-arm64-1.2026.10.zip");
    assert.equal(mac.bytes, 53860643);
    assert.equal(
      mac.sha256,
      "2048ee3fcaa99e43db4ff5e242b06ee9c0346c047f4649eec61fcf6f68b72372",
    );
    assert.equal(mac.executable, "plantuml");

    const linuxAmd64 = enginePlatform("linux-amd64");
    assert.equal(linuxAmd64.supported, true);
    assert.equal(linuxAmd64.asset, "native-plantuml-linux-amd64-1.2026.10.zip");
    assert.equal(linuxAmd64.bytes, 51097266);
    assert.equal(
      linuxAmd64.sha256,
      "ff48ceb0e2c01d80fa96f09d44c84c00f9b8625f711ccc64cd34de57742ba801",
    );

    const linuxArm64 = enginePlatform("linux-arm64");
    assert.equal(linuxArm64.supported, true);
    assert.equal(linuxArm64.asset, "native-plantuml-linux-arm64-1.2026.10.zip");
    assert.equal(linuxArm64.bytes, 49547067);
    assert.equal(
      linuxArm64.sha256,
      "ea47dd16801b249cf27a641acae507eae9398fcaa1794d94095f2da2c7ffc48a",
    );
  });

  test("Intel macOS, Windows and anything else are unsupported, with a reason", () => {
    const intel = enginePlatform("macos-x64");
    assert.equal(intel.supported, false);
    assert.match(intel.reason, /Intel macOS/);

    const windows = enginePlatform("windows-x64");
    assert.equal(windows.supported, false);

    for (const platform of ["", undefined, "sun-sparc", "macos", "linux"]) {
      const fallthrough = enginePlatform(platform);
      assert.equal(fallthrough.supported, false);
      assert.equal(typeof fallthrough.reason, "string");
      assert.notEqual(fallthrough.reason, "");
    }
  });
});

describe("engineLookup", () => {
  test("the unpacked engine wins over a plantuml on PATH", () => {
    const choice = engineLookup("/home/.config/herdr-app/plantuml-preview/plantuml", "plantuml");
    assert.equal(choice.kind, "unpacked");
    assert.deepEqual(choice.command, ["/home/.config/herdr-app/plantuml-preview/plantuml"]);
  });

  test("without the unpacked engine, a plantuml on PATH runs by name (never resolved)", () => {
    const choice = engineLookup(null, "plantuml");
    assert.equal(choice.kind, "path");
    assert.deepEqual(choice.command, ["plantuml"]);

    const alsoNull = engineLookup("", "/opt/homebrew/bin/plantuml");
    assert.equal(alsoNull.kind, "path");
    assert.deepEqual(alsoNull.command, ["plantuml"]);
  });

  test("with no engine anywhere, the message says what to run", () => {
    const choice = engineLookup(null, null);
    assert.equal(choice.kind, "missing");
    assert.equal(choice.command, undefined);
    assert.match(choice.message, /install/); // re-running the plugin's install downloads the engine
    assert.match(choice.message, /plantuml/); // or a plantuml on PATH
  });
});

describe("engineArgs", () => {
  const file = "/Users/me/proj/sequence.puml";
  const outDir = "/Users/me/.config/herdr-app/.plantuml-preview/2026-12-18T10-30-00-123Z";

  test("the light call is the verified invocation plus the transparent background", () => {
    const call = engineArgs({ file, outDir, dark: false });
    assert.deepEqual(call.argv, [
      "-tsvg",
      "-Playout=smetana",
      "-nometadata",
      "-SbackgroundColor=transparent",
      "-o",
      outDir,
      file,
    ]);
    // PlantUML's own colors: no palette parameters beyond the background.
    assert.equal(call.argv.filter((a) => a.startsWith("-S")).length, 1);
  });

  test("the dark call adds the neutral dark parameter set, transparent background in both", () => {
    const light = engineArgs({ file, outDir, dark: false });
    const dark = engineArgs({ file, outDir, dark: true });
    assert.ok(dark.argv.includes("-SbackgroundColor=transparent"));
    assert.ok(light.argv.includes("-SbackgroundColor=transparent"));
    const darkParams = dark.argv.filter((a) => a.startsWith("-S") && a !== "-SbackgroundColor=transparent");
    assert.deepEqual(darkParams, [
      "-SdefaultFontColor=#DDDDDD",
      "-SarrowColor=#AAAAAA",
      "-SarrowFontColor=#DDDDDD",
      "-SparticipantBackgroundColor=#2A2A2A",
      "-SparticipantBorderColor=#AAAAAA",
      "-SdatabaseBackgroundColor=#2A2A2A",
      "-SdatabaseBorderColor=#AAAAAA",
      "-SnoteBackgroundColor=#333333",
      "-SnoteBorderColor=#888888",
      "-SsequenceLifeLineBorderColor=#666666",
    ]);
    // Dark differs from light only by the palette parameters.
    const lightParams = light.argv.filter((a) => a.startsWith("-S"));
    assert.deepEqual(dark.argv.filter((a) => !darkParams.includes(a)), light.argv);
    assert.equal(light.argv.length, dark.argv.length - darkParams.length);
  });

  test("always an argument list, never a shell string; file last; cwd is the file's folder; 10 s", () => {
    for (const dark of [false, true]) {
      const call = engineArgs({ file, outDir, dark });
      assert.ok(Array.isArray(call.argv));
      assert.ok(call.argv.every((a) => typeof a === "string"));
      assert.equal(call.argv.at(-1), file); // the file path is the last argument
      assert.equal(call.argv.indexOf(file), call.argv.length - 1);
      assert.equal(call.cwd, "/Users/me/proj");
      assert.equal(call.timeoutMs, 10000);
      // The call carries no shell command and no stdin: the app's exec takes argv only.
      assert.deepEqual(Object.keys(call).sort(), ["argv", "cwd", "timeoutMs"]);
    }
    // Both separators make the file's folder (kept as written).
    assert.equal(engineArgs({ file: "C:\\proj\\seq.puml", outDir, dark: false }).cwd, "C:\\proj");
  });
});
