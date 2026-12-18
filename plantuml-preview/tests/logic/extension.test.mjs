// The extension decision the Files hook consults (the first function of the pure logic module):
// a name counts as a PlantUML file when its extension — the text after the last dot of its last
// path segment — is one of the five PlantUML extensions, whatever the letter case. Everything else
// is not a PlantUML file: other extensions, double extensions that end elsewhere, names without a
// dot, hidden dotfiles that carry no name before the dot, and anything that is not a string.
import { test, describe } from "node:test";
import assert from "node:assert/strict";
import { PLANTUML_EXTENSIONS, isPlantUmlFile } from "../../mods/my-files/plantuml-preview-logic.js";

describe("isPlantUmlFile", () => {
  test("each of the five extensions matches, lower case", () => {
    assert.equal(isPlantUmlFile("sequence.puml"), true);
    assert.equal(isPlantUmlFile("model.plantuml"), true);
    assert.equal(isPlantUmlFile("a.pu"), true);
    assert.equal(isPlantUmlFile("x.iuml"), true);
    assert.equal(isPlantUmlFile("y.wsd"), true);
  });

  test("any letter case matches", () => {
    assert.equal(isPlantUmlFile("SEQ.PUML"), true);
    assert.equal(isPlantUmlFile("Model.PlantUML"), true);
    assert.equal(isPlantUmlFile("A.Pu"), true);
    assert.equal(isPlantUmlFile("x.Iuml"), true);
    assert.equal(isPlantUmlFile("y.WSD"), true);
  });

  test("the last path segment decides, / and \\ both separate", () => {
    assert.equal(isPlantUmlFile("/Users/me/proj/sequence.puml"), true);
    assert.equal(isPlantUmlFile("proj/sequence.puml"), true);
    assert.equal(isPlantUmlFile("C:\\proj\\sequence.wsd"), true);
    // The folder's extension is not the file's.
    assert.equal(isPlantUmlFile("/Users/me.puml/notes.md"), false);
  });

  test("other extensions do not match", () => {
    assert.equal(isPlantUmlFile("readme.md"), false);
    assert.equal(isPlantUmlFile("diagram.png"), false);
    assert.equal(isPlantUmlFile("sequence.pum"), false);
    assert.equal(isPlantUmlFile("sequence.puml2"), false);
  });

  test("a name that only ends in a known extension by accident does not match", () => {
    // The last dot decides: a backup of a diagram is a .bak file.
    assert.equal(isPlantUmlFile("sequence.puml.bak"), false);
    assert.equal(isPlantUmlFile("sequence.wsd~"), false);
  });

  test("names without an extension do not match", () => {
    assert.equal(isPlantUmlFile("sequence"), false);
    assert.equal(isPlantUmlFile("puml"), false);
    assert.equal(isPlantUmlFile(""), false);
  });

  test("a hidden dotfile has no name before the dot and does not match", () => {
    assert.equal(isPlantUmlFile(".puml"), false);
    assert.equal(isPlantUmlFile(".pu"), false);
  });

  test("a trailing space is part of the extension", () => {
    assert.equal(isPlantUmlFile("sequence.puml "), false);
  });

  test("anything that is not a string is not a PlantUML file", () => {
    assert.equal(isPlantUmlFile(null), false);
    assert.equal(isPlantUmlFile(undefined), false);
    assert.equal(isPlantUmlFile(42), false);
    assert.equal(isPlantUmlFile({ name: "a.puml" }), false);
  });
});

describe("PLANTUML_EXTENSIONS", () => {
  test("is exactly the five extensions, lower case, with the dot", () => {
    assert.deepEqual(PLANTUML_EXTENSIONS, [".puml", ".plantuml", ".pu", ".iuml", ".wsd"]);
  });
});
