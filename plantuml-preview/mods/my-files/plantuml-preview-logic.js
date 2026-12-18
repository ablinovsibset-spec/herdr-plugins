// The decisions of plantuml-preview, pure and shared: no imports, no I/O, nothing from the app —
// the only place where the plugin's behavior is decided, so `node --test` can pin every rule
// (plantuml-preview/tests/logic/). The Files hook's marked block and the glue module
// (plantuml-preview.js, next to this file) consult these functions; neither changes a decision here.
//
// Filled in over several plugin versions: this one starts with the extension decision.

// The PlantUML extensions the preview recognizes, with the dot, lower case.
export const PLANTUML_EXTENSIONS = [".puml", ".plantuml", ".pu", ".iuml", ".wsd"];

const PLANTUML_EXTENSION_SET = new Set(PLANTUML_EXTENSIONS);

// isPlantUmlFile(NAME): true when NAME is a PlantUML file — the text after the last dot of its last
// path segment ("/" or "\" separate) is one of the five extensions, whatever the letter case. A name
// without a dot, a hidden dotfile (no name before the dot), and anything that is not a string is
// never a PlantUML file. Reads NAME, never changes it.
export function isPlantUmlFile(name) {
  if (typeof name !== "string") return false;
  const base = name.split(/[\\/]/).pop();
  const dot = base.lastIndexOf(".");
  if (dot <= 0) return false; // no dot, or the dotfile's leading dot
  return PLANTUML_EXTENSION_SET.has(base.slice(dot).toLowerCase());
}
