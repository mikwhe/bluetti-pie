#!/usr/bin/env python3
"""
check_images.py - which images do the Markdown files expect, and which are missing?

Run from anywhere:   python3 tools/check_images.py
Exit status 0 normally; with --strict it is 1 when any image is missing (handy before a release).

It reads every .md file in the repository, finds ![alt](path) images, resolves each path relative
to the Markdown file that uses it, and reports:
  * MISSING      referenced but not in the repository yet
  * UNREFERENCED present in docs/images but not used by any Markdown file
  * the list of image folders with how many images are present / expected
Standard library only.
"""
from __future__ import annotations

import argparse
import re
import sys
from collections import defaultdict
from pathlib import Path
from urllib.parse import unquote

ROOT = Path(__file__).resolve().parent.parent
IMG = re.compile(r"!\[[^\]]*\]\(([^)\s]+)(?:\s+\"[^\"]*\")?\)")
IMAGE_EXT = {".png", ".jpg", ".jpeg", ".gif", ".webp", ".svg"}
# a plain link (not an embed) whose target is an image file
LINK = re.compile(r"(?<!!)\[[^\]]*\]\(([^)\s#]+\.(?:png|jpe?g|gif|webp|svg))(?:\s+\"[^\"]*\")?\)", re.I)
FENCE = re.compile(r"^[ \t]*(```|~~~).*?^[ \t]*\1[ \t]*$", re.S | re.M)  # fences may be indented (inside list items)
INLINE = re.compile(r"`[^`\n]*`")


def markdown_files() -> list[Path]:
    return sorted(p for p in ROOT.rglob("*.md") if ".git" not in p.parts)


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--strict", action="store_true", help="exit 1 if any referenced image is missing")
    args = ap.parse_args()

    wanted: dict[Path, list[Path]] = defaultdict(list)  # image path -> markdown files using it
    for md in markdown_files():
        text = md.read_text(encoding="utf-8")
        text = re.sub(r"<!--.*?-->", "", text, flags=re.S)  # ignore commented-out images
        text = FENCE.sub("", text)  # ignore examples in code blocks
        text = INLINE.sub("", text)  # ...and in `inline code`
        for m in list(IMG.finditer(text)) + list(LINK.finditer(text)):
            target = m.group(1)
            if re.match(r"^[a-z]+://", target):
                continue  # web image
            wanted[(md.parent / unquote(target)).resolve()].append(md)

    missing = sorted(p for p in wanted if not p.is_file())
    present = sorted(p for p in wanted if p.is_file())

    images_dir = ROOT / "docs" / "images"
    on_disk = {p.resolve() for p in images_dir.rglob("*") if p.is_file() and p.suffix.lower() in IMAGE_EXT} if images_dir.is_dir() else set()
    unreferenced = sorted(on_disk - set(wanted))

    def rel(p: Path) -> str:
        try:
            return str(p.relative_to(ROOT))
        except ValueError:
            return str(p)

    print(f"{len(wanted)} images referenced, {len(present)} present, {len(missing)} missing\n")

    folders: dict[str, list[int]] = defaultdict(lambda: [0, 0])  # folder -> [present, expected]
    for p in wanted:
        key = rel(p.parent)
        folders[key][1] += 1
        if p.is_file():
            folders[key][0] += 1
    for key in sorted(folders):
        have, need = folders[key]
        print(f"  {key + '/':<34} {have}/{need}")

    if missing:
        print("\nMISSING (add these, with exactly these names):")
        for p in missing:
            users = ", ".join(sorted({rel(u) for u in wanted[p]}))
            print(f"  {rel(p)}    <- {users}")
    if unreferenced:
        print("\nUNREFERENCED (in docs/images but no Markdown file uses them):")
        for p in unreferenced:
            print(f"  {rel(p)}")
    if not missing and not unreferenced:
        print("\nAll images are present and used.")
    return 1 if (args.strict and missing) else 0


if __name__ == "__main__":
    sys.exit(main())
