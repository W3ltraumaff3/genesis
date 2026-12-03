"""Render all GENESIS audio and record PCM hashes (docs/specs/audio.md §7).

    python godot/tools/audio/build_all.py            # render into godot/assets/audio, update pcm_hashes.json
    python godot/tools/audio/build_all.py --verify   # render into a temp dir and compare with pcm_hashes.json
    python godot/tools/audio/build_all.py --only sfx # one group: sfx, ambience or music

Needs Python 3.10+ with numpy, scipy and soundfile, and ffmpeg (libvorbis) on
PATH for bit-exact OGG files. The hashes are taken from the 16-bit PCM before
encoding, so --verify proves the generators are deterministic.
"""
from __future__ import annotations

import argparse
import json
import os
import sys
import tempfile
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gen_ambience  # noqa: E402
import gen_music  # noqa: E402
import gen_sfx  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))
ASSETS = os.path.normpath(os.path.join(HERE, "..", "..", "assets", "audio"))
HASHES = os.path.join(HERE, "pcm_hashes.json")
GROUPS = {"sfx": gen_sfx, "ambience": gen_ambience, "music": gen_music}


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--verify", action="store_true")
    ap.add_argument("--only", default="")
    a = ap.parse_args()
    groups = [g for g in a.only.split(",") if g] or list(GROUPS)
    root = tempfile.mkdtemp(prefix="genesis-audio-") if a.verify else ASSETS
    hashes: dict[str, str] = {}
    for g in groups:
        t = time.time()
        print(f"[{g}]")
        hashes.update(GROUPS[g].build(out=os.path.join(root, g)))
        print(f"  ({time.time() - t:.0f} s)")
    old = {}
    if os.path.exists(HASHES):
        with open(HASHES, encoding="utf-8") as f:
            old = json.load(f)
    if a.verify:
        bad = [k for k, v in hashes.items() if old.get(k) != v]
        for k in bad:
            print(f"MISMATCH {k}: {old.get(k)} != {hashes[k]}")
        print(f"{len(hashes) - len(bad)}/{len(hashes)} files reproduce bit-exactly ({root})")
        return 1 if bad else 0
    old.update(hashes)
    with open(HASHES, "w", encoding="utf-8", newline="\n") as f:
        json.dump(dict(sorted(old.items())), f, indent=1)
        f.write("\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
