"""Import the licensed footstep pack (TomWinandySFX "Footsteps Sound FX - Essential
Collection Bundle") into the game.

    python godot/tools/audio/import_licensed_sfx.py [--src DIR] [--godot DIR] [--variants N]

The pack is a purchase of the project owner with no redistribution terms, so it
is treated like the licensed music: never committed, never uploaded. This tool
converts a curated subset into <godot>/assets/audio/licensed/footsteps/, a
folder git ignores (docs/specs/audio.md §4.1):

    <material>_<gait>_<nn>.ogg    material: grass, dirt, gravel, wood, mud,
                                  undergrowth, shallow_water, concrete, sand
                                  gait: walk, run   nn: 01..25

- Mono (the steps are 3D-positional), 44.1 kHz OGG Vorbis q4.
- Loudness: each step's loudest 100 ms (K-weighted) is pulled 70 % of the way
  toward the others, then each material/gait group is moved so its mean sits
  on the tier target (walk -27 dB, run -24 dB, the level of the synthesised
  steps). The pack's natural soft/hard spread survives, no step jumps out;
  peaks are capped at -8 dBFS.
- Leading silence is trimmed to 5 ms so the step lands on the foot-plant.
"""
from __future__ import annotations

import argparse
import glob
import os
import re
import shutil
import subprocess
import sys
import tempfile

import numpy as np
import soundfile as sf

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import dsp  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))
GODOT = os.path.normpath(os.path.join(HERE, "..", ".."))
DEFAULT_SRC = "D:/Game Dev Assets/SFX/Footsteps - TomWinandySFX Essential Collection"
# game material -> (pack folder, file tag)
MATERIALS = {
    "grass": ("Grass", "grass"),
    "dirt": ("Dirt", "dirt"),
    "gravel": ("Gravel", "gravel"),
    "wood": ("Wood", "wood"),
    "mud": ("Mud", "mud"),
    "undergrowth": ("Undergrowth & Leaves", "UndergrowthLeaves"),
    "shallow_water": ("Shallow Water Wet Surface", "shallow-water"),
    "concrete": ("Concrete", "concrete"),
    "sand": ("Sand", "sand"),
}
GAITS = ["walk", "run"]
TARGET = {"walk": -27.0, "run": -24.0}   # loudest-100-ms K-weighted level, dB
PULL = 0.7
PEAK_CAP_DB = -8.0


def loudest_100ms(x: np.ndarray) -> float:
    y = dsp.k_weight(x)
    w = dsp.n_of(0.1)
    if len(y) <= w:
        return 10 * np.log10(np.mean(y ** 2) + 1e-12) - 0.691
    cs = np.concatenate([[0.0], np.cumsum(y ** 2)])
    ms = (cs[w:] - cs[:-w]) / w
    return float(10 * np.log10(ms.max() + 1e-12) - 0.691)


def trim_lead(x: np.ndarray) -> np.ndarray:
    a = np.abs(x)
    idx = np.nonzero(a > a.max() * 0.02)[0]
    start = max(0, int(idx[0]) - dsp.n_of(0.005)) if len(idx) else 0
    y = x[start:].copy()
    k = min(len(y), dsp.n_of(0.002))
    y[:k] *= np.linspace(0, 1, k)
    return y


def encode(x: np.ndarray, path: str) -> None:
    ff = shutil.which("ffmpeg")
    fd, tmp = tempfile.mkstemp(suffix=".wav")
    os.close(fd)
    try:
        sf.write(tmp, x.astype(np.float32), dsp.SR, subtype="FLOAT")
        if ff:
            subprocess.run([ff, "-y", "-loglevel", "error", "-i", tmp, "-c:a", "libvorbis", "-q:a", "4",
                            "-fflags", "+bitexact", "-flags:a", "+bitexact", "-serial_offset", "1",
                            "-map_metadata", "-1", path], check=True)
        else:
            sf.write(path, x.astype(np.float32), dsp.SR, format="OGG", subtype="VORBIS")
    finally:
        os.remove(tmp)


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--src", default=DEFAULT_SRC, help="the extracted pack (one folder per material)")
    ap.add_argument("--godot", default=GODOT, help="the godot/ project folder to populate")
    ap.add_argument("--variants", type=int, default=25, help="steps per material and gait (max 25)")
    a = ap.parse_args()
    if not os.path.isdir(a.src):
        print(f"Pack not found at {a.src}")
        return 1
    out = os.path.join(a.godot, "assets", "audio", "licensed", "footsteps")
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, ".gitignore"), "w", encoding="utf-8", newline="\n") as f:
        f.write("# Licensed TomWinandySFX footsteps: never commit (see ../README.md).\n*\n")
    total = 0
    for mat, (folder, tag) in MATERIALS.items():
        for gait in GAITS:
            files = sorted(glob.glob(os.path.join(a.src, folder, f"*FS_{tag}_{gait}_*.wav")))[:a.variants]
            steps = []
            for wav in files:
                x, sr = sf.read(wav, always_2d=True)
                assert sr == dsp.SR, f"{wav}: {sr} Hz"
                m = trim_lead(x.mean(axis=1) - x.mean())
                lvl = loudest_100ms(m)
                steps.append(m * dsp.undb((TARGET[gait] - lvl) * PULL))
            # second pass: move the group's mean onto the target, then cap peaks
            offset = TARGET[gait] - float(np.mean([loudest_100ms(y) for y in steps])) if steps else 0.0
            levels = []
            for i, y in enumerate(steps, start=1):
                y = y * dsp.undb(offset)
                peak = float(np.max(np.abs(y)))
                if peak > dsp.undb(PEAK_CAP_DB):
                    y *= dsp.undb(PEAK_CAP_DB) / peak
                levels.append(loudest_100ms(y))
                encode(y, os.path.join(out, f"{mat}_{gait}_{i:02d}.ogg"))
                total += 1
            if levels:
                print(f"  {mat:14} {gait:5} {len(files):2d} files  level {np.mean(levels):6.1f} dB "
                      f"(spread {np.min(levels):.1f} .. {np.max(levels):.1f})", flush=True)
            else:
                print(f"  {mat:14} {gait:5} no files matched in {folder}")
    print(f"{total} steps written to {out}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
