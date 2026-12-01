// Excerpt of the stock Herdr desktop Files mod (~/.config/herdr-app/mods/files/main.js, 0.1.18).
// Test fixture for install.sh: the tree row builder (files and folders share one builder) with its
// two `mods/files/…svg` asset lines, plus the only other on_click in the file (the "←" button).
  show(path, cx) { this.preview = path; cx.notify(); }
  render() {
    return v_flex().size_full()
      .child(h_flex().id("files-back").child(button("<").on_click((_e, cx) => { this.show(null); cx.notify(); })))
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
