// The custom command grammar (spec #32): one shell-like line split into argv, with the four
// placeholders expanding wherever they stand. Pinned here: quotes and escapes split as a shell
// would; a placeholder's value is one argument even when the path has spaces; {line} and {col}
// are 1 without a line; a standalone {repo} vanishes when the file is not in a repository; an
// unknown placeholder is an error that names it; awk's braces are nobody's placeholder.
import { test, describe } from "node:test";
import assert from "node:assert/strict";
import { command } from "../../mods/link-to-editor/logic.js";
import { click } from "./fixtures.mjs";

const at = (over) => click({ line: 42, col: 7, ...over });

describe("command: the shell-like split", () => {
  test("plain words and paths split on runs of whitespace", () => {
    assert.deepEqual(command("code  -g   /a/b.ts", at()), ["code", "-g", "/a/b.ts"]);
    assert.deepEqual(command("code\t-g\t/a/b.ts", at()), ["code", "-g", "/a/b.ts"]);
  });

  test("single quotes are literal to the closing quote", () => {
    assert.deepEqual(command("echo 'a b  c' d", at()), ["echo", "a b  c", "d"]);
  });

  test("double quotes keep inner spaces", () => {
    assert.deepEqual(command('echo "a b  c" d', at()), ["echo", "a b  c", "d"]);
  });

  test("quotes may sit mid-token", () => {
    assert.deepEqual(command("foo'bar' baz", at()), ["foobar", "baz"]);
    assert.deepEqual(command('foo"bar baz" qux', at()), ["foobar baz", "qux"]);
  });

  test("a bare backslash makes the next character literal — spaces included", () => {
    assert.deepEqual(command("open /a\\ b/c.ts", at()), ["open", "/a b/c.ts"]);
    assert.deepEqual(command("echo \\{path\\}", at()), ["echo", "{path}"]);
  });

  test("inside double quotes only \\\" and \\\\ escape", () => {
    assert.deepEqual(command('echo "a \\"b\\" \\\\ c"', at()), ["echo", 'a "b" \\ c']);
    assert.deepEqual(command('echo "a\\rb"', at()), ["echo", "a\\rb"]);
  });

  test("a quoted but empty token stays an argument, as a shell keeps it", () => {
    assert.deepEqual(command('code "" x', at()), ["code", "", "x"]);
  });

  test("an unclosed quote is an error", () => {
    assert.throws(() => command("echo 'open", at()), /unclosed single quote/);
    assert.throws(() => command('echo "open', at()), /unclosed double quote/);
  });

  test("an empty line is no arguments at all", () => {
    assert.deepEqual(command("", at()), []);
    assert.deepEqual(command("   ", at()), []);
  });

  test("content after a standalone {repo} — even one escaped character — keeps the token", () => {
    assert.deepEqual(command("tool {repo}\\", at({ repo: null })), ["tool", "\\"]);
  });

  test("a literal { after a standalone {repo} keeps the token", () => {
    assert.deepEqual(command("{repo}{ {path}", at({ path: "/p", repo: null })), ["{", "/p"]);
  });
});

describe("command: the placeholders", () => {
  test("{path} is one argument even when the path has spaces — never re-split", () => {
    assert.deepEqual(command("code {path}", at({ path: "/a b/c ts.ts" })),
      ["code", "/a b/c ts.ts"]);
  });

  test("a placeholder inside a token stays part of it: subl {path}:{line}:{col}", () => {
    assert.deepEqual(command("subl {path}:{line}:{col}", at({ path: "/a b/c.ts" })),
      ["subl", "/a b/c.ts:42:7"]);
  });

  test("{line} and {col} are 1 without a line", () => {
    assert.deepEqual(command("idea --line {line} {path}", at({ line: null, col: null })),
      ["idea", "--line", "1", "/Users/me/proj/src/app.ts"]);
    assert.deepEqual(command("x {col}", at({ line: 42, col: null })),
      ["x", "1"]);
  });

  test("a standalone {repo} is the repo, and vanishes when there is none", () => {
    assert.deepEqual(command("git -C {repo} diff", at({ repo: "/Users/me/proj" })),
      ["git", "-C", "/Users/me/proj", "diff"]);
    assert.deepEqual(command("git -C {repo} diff", at({ repo: null })),
      ["git", "-C", "diff"]);
  });

  test("a {repo} inside a larger token expands to an empty string when there is none", () => {
    assert.deepEqual(command("tool --repo={repo} open", at({ repo: null })),
      ["tool", "--repo=", "open"]);
  });

  test("a quoted {repo} with no repo stays an empty argument", () => {
    assert.deepEqual(command('tool "{repo}"', at({ repo: null })), ["tool", ""]);
  });

  test("placeholders expand inside double quotes, never inside single quotes", () => {
    assert.deepEqual(command('open "{path}"', at({ path: "/a b/c.ts" })), ["open", "/a b/c.ts"]);
    assert.deepEqual(command("open '{path}'", at({ path: "/a b/c.ts" })), ["open", "{path}"]);
  });

  test("braces that are not a placeholder shape stay literal — awk survives", () => {
    assert.deepEqual(command("awk '{print $1}' {path}", at()),
      ["awk", "{print $1}", "/Users/me/proj/src/app.ts"]);
  });

  test("an unknown placeholder is an error that names it", () => {
    assert.throws(() => command("edit {file} now", at()), /unknown placeholder \{file\}/);
    assert.throws(() => command("edit {PATH}", at()), /unknown placeholder \{PATH\}/);
  });

  test("the click may be bare — the link's defaults still apply", () => {
    assert.deepEqual(command("idea --line {line} {path}", { link: { path: "/p.ts" } }),
      ["idea", "--line", "1", "/p.ts"]);
  });
});
