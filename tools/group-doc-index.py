#!/usr/bin/env python3
"""Group the pinned DDox module index without rewriting its rendered Ddoc."""
import argparse
from collections import defaultdict
from html import escape
from html.parser import HTMLParser
from pathlib import Path
import re

MARKER = "<!-- imagery-d: grouped module index -->"


class ModuleTable(HTMLParser):
    """Locate the overview table and retain complete, unmodified module rows."""

    def __init__(self, source):
        super().__init__()
        self.source = source
        self.line_offsets = [0]
        self.line_offsets.extend(m.end() for m in re.finditer("\n", source))
        self.main_depth = 0
        self.table_depth = 0
        self.start = self.end = None
        self.header = None
        self.rows = {}
        self.row_start = None
        self.column = 0
        self.name = self.href = ""
        self.in_name = False

    def source_offset(self):
        line, column = self.getpos()
        return self.line_offsets[line - 1] + column

    def handle_starttag(self, tag, attrs):
        attrs = dict(attrs)
        if tag == "div":
            if self.main_depth:
                self.main_depth += 1
            elif attrs.get("id") == "main-contents":
                self.main_depth = 1
        if not self.main_depth or self.end is not None:
            return
        if tag == "table":
            if not self.table_depth:
                self.start = self.source_offset()
            self.table_depth += 1
        if self.table_depth != 1:
            return
        if tag == "tr":
            self.row_start = self.source_offset()
            self.column = 0
            self.name = self.href = ""
        elif tag == "td":
            self.column += 1
        elif tag == "a" and self.column == 1:
            self.in_name = True
            self.href = attrs.get("href", "")

    def handle_data(self, data):
        if self.in_name:
            self.name += data

    def handle_endtag(self, tag):
        if self.table_depth == 1:
            if tag == "a":
                self.in_name = False
            elif tag == "tr" and self.row_start is not None:
                end = self.source.index(">", self.source_offset()) + 1
                row = self.source[self.row_start:end]
                if self.header is None:
                    labels = re.sub(r"<[^>]*>", " ", row).split()
                    if labels != ["Module", "Description"]:
                        raise ValueError("unexpected DDox overview table header")
                    self.header = row
                else:
                    name = self.name.strip()
                    expected_href = "./" + name.replace(".", "/") + ".html"
                    if (self.column != 2 or
                            not re.fullmatch(r"imagery(?:\.[A-Za-z_]\w*)*", name) or
                            self.href != expected_href or name in self.rows):
                        raise ValueError("unexpected or duplicate DDox module row: " + name)
                    self.rows[name] = row
                self.row_start = None
        if tag == "table" and self.table_depth:
            self.table_depth -= 1
            if not self.table_depth:
                self.end = self.source.index(">", self.source_offset()) + 1
        if tag == "div" and self.main_depth:
            self.main_depth -= 1


def group_index(index):
    source = index.read_text(encoding="utf-8")
    if MARKER in source:
        return  # Re-running the build step must not nest or duplicate groups.
    table = ModuleTable(source)
    table.feed(source)
    if table.end is None or not table.rows:
        raise ValueError("DDox module overview is missing or empty")
    groups = defaultdict(list)
    for name in sorted(table.rows):
        package = name.rpartition(".")[0] or name
        groups[package].append(table.rows[name])
    packages = sorted(groups, key=lambda p: (p != "imagery", p))
    anchor = lambda package: "modules-" + package.replace(".", "-")
    links = [f'<a href="#{anchor(p)}"><code>{escape(p)}</code></a>'
             for p in packages]
    sections = [MARKER, '<p>Module groups: ' + " &middot; ".join(links) + "</p>"]
    for package in packages:
        sections.extend([
            f'<section id="{anchor(package)}">',
            f'<h2><code>{escape(package)}</code></h2>',
            '<table><col class="caption"/>',
            "<thead>" + table.header + "</thead><tbody>",
            *groups[package],
            "</tbody></table></section>",
        ])
    index.write_text(source[:table.start] + "\n".join(sections) +
                     source[table.end:], encoding="utf-8")
    print(f"DOC_MODULE_GROUPS=PASS; modules={len(table.rows)} groups={len(groups)}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("site", type=Path)
    args = parser.parse_args()
    group_index(args.site / "index.html")
