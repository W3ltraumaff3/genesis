#!/usr/bin/env python3
"""Stamps a release version into the Godot project before an export.

  python godot/tools/release/set_version.py v0.2.0        # or 0.2.0, v0.3.0-beta.1

Sets application/config/version in project.godot (shown in the menu and
checked in the multiplayer handshake, so host and clients must match) and the
Windows file/product version (numeric a.b.c.0) in export_presets.cfg.
The release workflow runs this on the checked-out tag; the changes are not
committed. Prints the version it set.
"""
from __future__ import annotations

import re
import sys
from pathlib import Path

PROJECT = Path(__file__).resolve().parents[2]
VERSION_RE = re.compile(r"^v?(\d+)\.(\d+)\.(\d+)(-[0-9A-Za-z.\-]+)?$")


def stamp(text: str, pattern: str, value: str) -> tuple[str, int]:
    return re.subn(pattern, lambda m: m.group(1) + value + '"', text, flags=re.MULTILINE)


def main() -> int:
    if len(sys.argv) != 2:
        print(__doc__, file=sys.stderr)
        return 2
    m = VERSION_RE.match(sys.argv[1].strip())
    if not m:
        print(f"set_version: '{sys.argv[1]}' is not a version like v1.2.3 or v1.2.3-beta.1", file=sys.stderr)
        return 2
    version = sys.argv[1].strip().removeprefix("v")
    numeric = f"{m.group(1)}.{m.group(2)}.{m.group(3)}.0"

    project = PROJECT / "project.godot"
    text, n = stamp(project.read_text(encoding="utf-8"), r'^(config/version=")[^"]*"', version)
    if n != 1:
        print("set_version: config/version not found in project.godot", file=sys.stderr)
        return 1
    project.write_text(text, encoding="utf-8")

    presets = PROJECT / "export_presets.cfg"
    text = presets.read_text(encoding="utf-8")
    text, n1 = stamp(text, r'^(application/file_version=")[^"]*"', numeric)
    text, n2 = stamp(text, r'^(application/product_version=")[^"]*"', numeric)
    if n1 == 0 or n1 != n2:
        print("set_version: Windows version fields not found in export_presets.cfg", file=sys.stderr)
        return 1
    presets.write_text(text, encoding="utf-8")
    print(version)
    return 0


if __name__ == "__main__":
    sys.exit(main())
