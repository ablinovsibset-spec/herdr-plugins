// The preset data the handler opens files with: the nine editors of spec #32, in the order they
// are preferred when nothing is pinned, each with the per-platform find spec and the argv its
// launcher takes at a line and column, a line only, and neither. The argv lines are pinned
// literally from the spec's table — an expected value is never recomputed by the test.
import { test, describe } from "node:test";
import assert from "node:assert/strict";
import { PRESETS, TITLE, platformFind, urlOpenArgv } from "../../mods/link-to-editor/presets.js";
import { preset } from "./fixtures.mjs";

describe("PRESETS", () => {
  test("the nine presets of the spec, in preference order", () => {
    assert.deepEqual(PRESETS.map((p) => p.id), [
      "openide-pro", "openide", "zed", "vscode", "vscode-insiders",
      "cursor", "windsurf", "sublime", "idea",
    ]);
  });
});

describe("the mod's shared constants", () => {
  // The palette entry spells the command "Link-to-editor: settings"; the toasts (link.js) and the
  // overlay's header (main.js) take the title from presets.js, once.
  test("the title the toasts and the overlay spell", () => {
    assert.equal(TITLE, "Link-to-editor");
  });
});

describe("OpenIDE Pro", () => {
  test("launches with --line and --column, launcher first", () => {
    assert.deepEqual(preset("openide-pro").argv({ path: "/a/b.ts", line: 42, col: 7 }),
      ["openide-pro", "--line", "42", "--column", "7", "/a/b.ts"]);
  });

  test("a line without a column: --line, never --column", () => {
    assert.deepEqual(preset("openide-pro").argv({ path: "/a/b.ts", line: 42 }),
      ["openide-pro", "--line", "42", "/a/b.ts"]);
  });

  test("neither line nor column: just the launcher and the path", () => {
    assert.deepEqual(preset("openide-pro").argv({ path: "/a/b.ts" }),
      ["openide-pro", "/a/b.ts"]);
  });
});

describe("OpenIDE", () => {
  test("launches with --line and --column like Pro", () => {
    assert.deepEqual(preset("openide").argv({ path: "/a/b.ts", line: 42, col: 7 }),
      ["openide", "--line", "42", "--column", "7", "/a/b.ts"]);
  });

  test("a line without a column: --line, never --column", () => {
    assert.deepEqual(preset("openide").argv({ path: "/a/b.ts", line: 42 }),
      ["openide", "--line", "42", "/a/b.ts"]);
  });

  test("neither line nor column: just the launcher and the path", () => {
    assert.deepEqual(preset("openide").argv({ path: "/a/b.ts" }),
      ["openide", "/a/b.ts"]);
  });
});

describe("Zed", () => {
  // [memory] pin — research notes #30 §5, `zed --line N[:M] path`: one value token after --line.
  // The prototype check must confirm the flag name and the joined line:column form.
  test("line and column as one --line value", () => {
    assert.deepEqual(preset("zed").argv({ path: "/a/b.ts", line: 42, col: 7 }),
      ["zed", "--line", "42:7", "/a/b.ts"]);
  });

  test("a line without a column: the bare line", () => {
    assert.deepEqual(preset("zed").argv({ path: "/a/b.ts", line: 42 }),
      ["zed", "--line", "42", "/a/b.ts"]);
  });

  test("neither line nor column: no --line flag", () => {
    assert.deepEqual(preset("zed").argv({ path: "/a/b.ts" }),
      ["zed", "/a/b.ts"]);
  });
});

describe("VS Code", () => {
  test("-g with path:line:column", () => {
    assert.deepEqual(preset("vscode").argv({ path: "/a/b.ts", line: 42, col: 7 }),
      ["code", "-g", "/a/b.ts:42:7"]);
  });

  test("-g with path:line", () => {
    assert.deepEqual(preset("vscode").argv({ path: "/a/b.ts", line: 42 }),
      ["code", "-g", "/a/b.ts:42"]);
  });

  test("neither line nor column: the plain path, no -g", () => {
    assert.deepEqual(preset("vscode").argv({ path: "/a/b.ts" }),
      ["code", "/a/b.ts"]);
  });
});

// VS Code, Insiders, Cursor and Windsurf share the `-g` grammar (Cursor and Windsurf are forks);
// each preset pins all three positions with its own launcher word.
const GOTO_CASES = [
  ["line and column", { line: 42, col: 7 }, "/a/b.ts:42:7"],
  ["a line only", { line: 42 }, "/a/b.ts:42"],
  ["no position", {}, "/a/b.ts"],
];

for (const [id, command] of [["vscode-insiders", "code-insiders"], ["cursor", "cursor"], ["windsurf", "windsurf"]]) {
  describe(`the -g grammar of ${preset(id).label}`, () => {
    for (const [name, at, joined] of GOTO_CASES) {
      test(`${name}: ${command} -g`, () => {
        assert.deepEqual(preset(id).argv({ path: "/a/b.ts", ...at }),
          [command, ...(joined === "/a/b.ts" ? [] : ["-g"]), joined]);
      });
    }
  });
}

describe("Sublime Text", () => {
  test("the path with a :line:column suffix", () => {
    assert.deepEqual(preset("sublime").argv({ path: "/a/b.ts", line: 42, col: 7 }),
      ["subl", "/a/b.ts:42:7"]);
  });

  test("a line only: the path with a :line suffix", () => {
    assert.deepEqual(preset("sublime").argv({ path: "/a/b.ts", line: 42 }),
      ["subl", "/a/b.ts:42"]);
  });

  test("neither: the plain path", () => {
    assert.deepEqual(preset("sublime").argv({ path: "/a/b.ts" }),
      ["subl", "/a/b.ts"]);
  });
});

describe("JetBrains IDEA", () => {
  // [memory] pin — spec #32's `idea --line <line> <path>`; the column of the link is not sent
  // (research #30 §5 saw an optional --column the spec dropped; the prototype may restore it).
  test("--line with the path; the column stays behind", () => {
    assert.deepEqual(preset("idea").argv({ path: "/a/b.ts", line: 42, col: 7 }),
      ["idea", "--line", "42", "/a/b.ts"]);
  });

  test("a line only: the same --line form", () => {
    assert.deepEqual(preset("idea").argv({ path: "/a/b.ts", line: 42 }),
      ["idea", "--line", "42", "/a/b.ts"]);
  });

  test("neither: the plain path", () => {
    assert.deepEqual(preset("idea").argv({ path: "/a/b.ts" }),
      ["idea", "/a/b.ts"]);
  });
});

describe("the argv every preset builds", () => {
  // A column never travels alone: the link grammar puts a column behind a line, and every argv
  // builder guards it, so { col } without { line } reads as no position at all.
  const NO_POSITION = {
    "openide-pro": ["openide-pro", "/a/b.ts"],
    openide: ["openide", "/a/b.ts"],
    zed: ["zed", "/a/b.ts"],
    vscode: ["code", "/a/b.ts"],
    "vscode-insiders": ["code-insiders", "/a/b.ts"],
    cursor: ["cursor", "/a/b.ts"],
    windsurf: ["windsurf", "/a/b.ts"],
    sublime: ["subl", "/a/b.ts"],
    idea: ["idea", "/a/b.ts"],
  };

  test("a column without a line is no position, for every preset", () => {
    for (const p of PRESETS) {
      assert.deepEqual(p.argv({ path: "/a/b.ts", col: 7 }), NO_POSITION[p.id], p.id);
    }
  });

  test("every preset can open without a position when only its app was found", () => {
    for (const p of PRESETS) {
      assert.equal(p.canOpenWithoutPosition, true, p.id);
    }
  });

  test("exactly the four URL presets carry a scheme, spelled as the spec has it", () => {
    assert.deepEqual(
      PRESETS.filter((p) => p.urlScheme !== undefined).map((p) => [p.id, p.urlScheme]),
      [
        ["vscode", "vscode"],
        ["vscode-insiders", "vscode-insiders"],
        ["cursor", "cursor"],
        ["windsurf", "windsurf"],
      ],
    );
  });

  test("every preset has a label", () => {
    assert.deepEqual(PRESETS.map((p) => p.label), [
      "OpenIDE Pro", "OpenIDE", "Zed", "VS Code", "VS Code Insiders",
      "Cursor", "Windsurf", "Sublime Text", "JetBrains IDEA",
    ]);
  });

  test("the per-platform find specs of the spec's table, pinned", () => {
    // [memory] / assumption pins — see the report: the launcher paths inside the OpenIDE, Zed,
    // Insiders, Cursor and Windsurf bundles and the IDEA bundle path are unconfirmed until the
    // prototype or a `test -d`/`test -f` on a real machine checks them. The macOS key is `find.macos` —
    // the runtime's platform value ("macos", never "darwin": herdr.d.ts, window().platform).
    assert.deepEqual(PRESETS.map((p) => p.find), [
      {
        macos: { bundle: "/Applications/OpenIDE Pro.app", launcher: "Contents/MacOS/openide" },
        other: { command: "openide-pro" },
      },
      {
        macos: { bundle: "/Applications/OpenIDE.app", launcher: "Contents/MacOS/openide" },
        other: { command: "openide" },
      },
      {
        macos: { bundle: "/Applications/Zed.app", launcher: "Contents/MacOS/cli" },
        other: { command: "zed" },
      },
      {
        macos: {
          bundle: "/Applications/Visual Studio Code.app",
          launcher: "Contents/Resources/app/bin/code",
        },
        other: { command: "code" },
      },
      {
        macos: {
          bundle: "/Applications/Visual Studio Code - Insiders.app",
          launcher: "Contents/Resources/app/bin/code-insiders",
        },
        other: { command: "code-insiders" },
      },
      {
        macos: { bundle: "/Applications/Cursor.app", launcher: "Contents/Resources/app/bin/cursor" },
        other: { command: "cursor" },
      },
      {
        macos: { bundle: "/Applications/Windsurf.app", launcher: "Contents/Resources/app/bin/windsurf" },
        other: { command: "windsurf" },
      },
      {
        macos: {
          bundle: "/Applications/Sublime Text.app",
          launcher: "Contents/SharedSupport/bin/subl",
        },
        other: { command: "subl" },
      },
      {
        macos: { bundle: "/Applications/IntelliJ IDEA.app", launcher: "Contents/MacOS/idea" },
        other: { command: "idea" },
      },
    ]);
  });
});

describe("platformFind", () => {
  test("on macOS the launcher joins onto the bundle", () => {
    assert.deepEqual(platformFind(preset("vscode"), "macos"), {
      kind: "bundle",
      bundle: "/Applications/Visual Studio Code.app",
      launcherPath: "/Applications/Visual Studio Code.app/Contents/Resources/app/bin/code",
    });
  });

  test("the launcher path with a space in it stays whole (OpenIDE Pro)", () => {
    assert.deepEqual(platformFind(preset("openide-pro"), "macos"), {
      kind: "bundle",
      bundle: "/Applications/OpenIDE Pro.app",
      launcherPath: "/Applications/OpenIDE Pro.app/Contents/MacOS/openide",
    });
  });

  test("any other platform reads find.other — the command on PATH", () => {
    assert.deepEqual(platformFind(preset("zed"), "linux"), { kind: "command", command: "zed" });
    assert.deepEqual(platformFind(preset("idea"), "windows"), { kind: "command", command: "idea" });
  });
});

describe("urlOpenArgv", () => {
  // The spec's fallback for the four URL presets: when only the app was found (no launcher), the
  // scheme opens the file at the position the missing launcher would have carried —
  // `<scheme>://file/<path>[:<line>[:<col>]]`, opened with `open` on macOS, `xdg-open` elsewhere.
  // The platform argument is a window()?.platform value — "macos", never "darwin".
  test("the URL carries the path, the line and the column", () => {
    assert.deepEqual(urlOpenArgv(preset("vscode"), { path: "/a/b.ts", line: 42, col: 7 }, "macos"),
      ["open", "vscode://file/a/b.ts:42:7"]);
    assert.deepEqual(urlOpenArgv(preset("vscode-insiders"), { path: "/a/b.ts", line: 42, col: 7 }, "macos"),
      ["open", "vscode-insiders://file/a/b.ts:42:7"]);
    assert.deepEqual(urlOpenArgv(preset("cursor"), { path: "/a/b.ts", line: 42, col: 7 }, "macos"),
      ["open", "cursor://file/a/b.ts:42:7"]);
    assert.deepEqual(urlOpenArgv(preset("windsurf"), { path: "/a/b.ts", line: 42, col: 7 }, "macos"),
      ["open", "windsurf://file/a/b.ts:42:7"]);
  });

  test("a line without a column: the line only", () => {
    assert.deepEqual(urlOpenArgv(preset("vscode"), { path: "/a/b.ts", line: 42 }, "macos"),
      ["open", "vscode://file/a/b.ts:42"]);
  });

  test("no position: the plain file URL", () => {
    assert.deepEqual(urlOpenArgv(preset("cursor"), { path: "/a/b.ts" }, "macos"),
      ["open", "cursor://file/a/b.ts"]);
  });

  test("a column without a line is no position, as in every argv", () => {
    assert.deepEqual(urlOpenArgv(preset("vscode"), { path: "/a/b.ts", col: 7 }, "macos"),
      ["open", "vscode://file/a/b.ts"]);
  });

  test("a null position is an absent one — the handler passes the link's fields as they came", () => {
    assert.deepEqual(urlOpenArgv(preset("vscode"), { path: "/a/b.ts", line: null, col: null }, "macos"),
      ["open", "vscode://file/a/b.ts"]);
  });

  test("anywhere but macOS the URL opens with xdg-open", () => {
    assert.deepEqual(urlOpenArgv(preset("vscode"), { path: "/a/b.ts", line: 42 }, "linux"),
      ["xdg-open", "vscode://file/a/b.ts:42"]);
  });

  test("presets without a scheme have no URL: null — the caller opens the app itself", () => {
    for (const id of ["openide-pro", "openide", "zed", "sublime", "idea"]) {
      assert.equal(urlOpenArgv(preset(id), { path: "/a/b.ts", line: 42, col: 7 }, "macos"), null, id);
    }
  });
});
