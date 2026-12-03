#!/usr/bin/env python3
"""Builds godot/icon.ico (the Windows exe icon) from godot/icon.svg.

Godot renders the SVG at every size (tools/release/render_icon.gd), so small
sizes stay crisp; Pillow packs them into one multi-size .ico.

Usage:
  python godot/tools/release/make_icon.py [--godot PATH]
Needs Pillow (pip install pillow). Re-run after changing icon.svg and commit
icon.ico.
"""
from __future__ import annotations

import argparse
import os
import subprocess
import sys
import tempfile
from pathlib import Path

PROJECT = Path(__file__).resolve().parents[2]
DEFAULT_GODOT = Path.home() / "Downloads" / "Godot_v4.7.2-stable_win64.exe" / "Godot_v4.7.2-stable_win64_console.exe"
SIZES = [16, 20, 24, 32, 40, 48, 64, 128, 256]


def find_godot(arg: str | None) -> str:
    for cand in (arg, os.environ.get("GODOT"), str(DEFAULT_GODOT)):
        if cand and Path(cand).exists():
            return cand
    return "godot"


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--godot")
    args = ap.parse_args()
    try:
        from PIL import Image
    except ImportError:
        print("make_icon: Pillow is required (pip install pillow)", file=sys.stderr)
        return 1

    with tempfile.TemporaryDirectory() as tmp:
        cmd = [find_godot(args.godot), "--headless", "--path", str(PROJECT),
               "-s", "res://tools/release/render_icon.gd", "--", f"out={tmp}"]
        subprocess.run(cmd, check=True)
        images = [Image.open(Path(tmp) / f"icon_{s}.png").convert("RGBA") for s in SIZES]
        for im in images:
            im.load()
        images[-1].save(PROJECT / "icon.ico", format="ICO", sizes=[(s, s) for s in SIZES],
                     append_images=images[:-1])
    print(f"make_icon: wrote {PROJECT / 'icon.ico'}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
