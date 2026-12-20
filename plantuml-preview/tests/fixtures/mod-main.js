// Excerpt of the stock Herdr desktop Files mod (~/.config/herdr-app/mods/files/main.js, 0.1.21).
// Test fixture for install.sh — text for its anchors and edits, never executed: the stock imports
// (the herdr import is the line the hook's glue import anchors after), the opening line of show
// (the first anchor: the hook resets the preview state there), the render header with its
// file-name element (the second anchor), the content branch of render with its stock ternary (the
// third anchor, and the lines that must stay byte for byte after the hook's region), and the tree
// row builder with its click handler — the line files-drag patches, a different line, so the two
// patches do not collide.
// A lazy file browser for the focused pane's folder, with bounded read-only previews.
import { View, div, svg } from "gpui-kit";
import { v_flex, h_flex, Editor, EditorState } from "gpui-base";
import { spaces, panes, focused, exec, readTextFile, watchFolder, theme, settings, window, props } from "herdr";
  show(path, cx) {
    cx.spawn(async () => {
        const text = await readTextFile(under(root, path), { on });
      this.code = EditorState.new({ language: LANG[ext] ?? ext, readonly: true, text });
      cx.notify();
    });
  }
  render(cx) {
    return v_flex().size_full()
      .child(h_flex().id("files-header")
        .child(button("←").on_click((_e, cx) => { this.show(null, cx); cx.notify(); }))
        .child(div().text("Files"))
        .child(div().flex_1())
        .child(div().flex_1().min_w(0).truncate().text_right().text_size(bare ? 12.5 : 12).text_color(t.dim).child(this.file ?? this.root?.split(/[\\/]/).pop() ?? "")))
      .when(Boolean(this.file), el => el.child(this.code
        ? Editor.new(this.code).font_family(font.font_family).text_size(font.font_size).flex_1().min_h(0)
        : div().p(12).text_color(t.dim).child(this.fileError || "Loading file…")));
      .when(!this.file && this.fileError, el => el.child(div().text_color(t.dim).child(this.fileError)))
      .children(this.rows("", 0, [], t));
  }
  rows(prefix, depth, out, t) {
    if (out.length >= TOTAL || depth > 40) return out;
    for (const entry of this.entries.get(prefix) ?? []) {
      if (out.length >= TOTAL) break;
      const path = prefix ? `${prefix}/${entry.name}` : entry.name, open = this.folders.has(path), mark = this.marks[`${this.root}/${path}`];
      out.push(h_flex().id(`file-${path}`).h(28).flex_none().pl(8 + depth * 18).pr(8).gap(7).items_center().rounded(7).cursor_pointer().hover(s => s.bg(t.hover))
        .on_click((_e, cx) => entry.dir ? this.toggle(path, cx) : this.show(path, cx))
        .child(entry.dir ? svg(`mods/files/chevron-${open ? "down" : "right"}.svg`).size(12).flex_none().text_color(t.dim) : div().w(12).flex_none())
        .child(svg(`mods/files/${entry.dir ? "folder" : "file"}.svg`).size(14).flex_none().text_color(t.muted))
        .child(div().flex_1().min_w(0).truncate().child(entry.name))
        .when(Boolean(mark), el => el.child(div().text_size(11).text_color(mark === "A" ? t.ansi2 : mark === "D" || mark === "U" ? t.ansi1 : t.blocked).child(mark)));
      if (entry.dir && open) this.rows(path, depth + 1, out, t);
    }
    return out;
  }
