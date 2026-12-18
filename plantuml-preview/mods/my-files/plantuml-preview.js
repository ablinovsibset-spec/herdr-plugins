// plantuml-preview: the glue module of the Files hook — the app API calls, the file access, the
// engine call, the image rendering and the watch loop will live here, so the marked block in
// main.js stays a thin hook. Written by the installer next to main.js (a relative import of the
// clone's own folder), filled in by a later version of the plugin.
//
// Empty of behavior for now: no imports, no top-level side effects (the app's check command runs a
// mod's initialization, so a mod must not do work at module top level), nothing exported yet.
