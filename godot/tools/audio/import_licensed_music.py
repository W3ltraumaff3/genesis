"""Import the licensed "Medieval Music" pack (INeedMusic.co) into the game.

    python godot/tools/audio/import_licensed_music.py [--src DIR] [--godot DIR] [--analyze]

The pack is licensed for use inside GENESIS only: it must never be committed
or distributed as standalone tracks. This tool reads the purchased WAVs
(--src; default C:/PythonProjekte/genesis/licensed-audio/medieval, else
D:/Game Dev Assets/Music/medieval/Medieval Music; loop/ + full/ or Loop/ + No Loop/)
and writes OGG Vorbis files into <godot>/assets/audio/licensed/medieval/,
a folder that git ignores (docs/specs/audio.md §5.4).

- Loudness: one plain gain per file to -18 LUFS integrated (the level of the
  original score), capped so the true peak stays at or below -1 dBFS. No
  limiter or fades, so the loop points stay exactly where the composer put them.
- Format: 48 kHz stereo OGG Vorbis, quality 5 (~160 kbps).
- Loops: the seam (last sample -> first sample) is measured before and after
  encoding and reported.
- --analyze prints tempo, energy, brightness and a major/minor guess per track
  (used for the mood mapping in audio.gd).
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
TARGET_LUFS = -18.0
CEILING_DBTP = -1.0
QUALITY = 5


# Where the purchased pack may be: next to the checkouts, or the owner's asset drive.
CANDIDATES = [
    "C:/PythonProjekte/genesis/licensed-audio/medieval",
    "D:/Game Dev Assets/Music/medieval/Medieval Music",
]
# The pack ships its folders as loop/ + full/ or Loop/ + "No Loop/".
KIND_DIRS = {"loop": ["loop", "Loop"], "full": ["full", "No Loop"]}


def default_src() -> str:
    d = os.path.dirname(os.path.normpath(os.path.join(GODOT, "..")))
    rel = [os.path.join(d, "licensed-audio", "medieval"), os.path.join(os.path.dirname(d), "licensed-audio", "medieval")]
    for cand in rel + CANDIDATES:
        if os.path.isdir(cand):
            return cand
    return CANDIDATES[0]


def wavs(src: str, kind: str) -> list[str]:
    for sub in KIND_DIRS[kind]:
        found = sorted(glob.glob(os.path.join(src, sub, "*.wav")))
        if found:
            return found
    return []


def track_id(path: str) -> str:
    """'Medieval Howdy Loop Main.wav' -> 'howdy'."""
    name = os.path.splitext(os.path.basename(path))[0]
    name = re.sub(r"^Medieval\s+", "", name, flags=re.I)
    name = re.sub(r"\s+Loop.*$", "", name, flags=re.I)
    return name.strip().lower().replace(" ", "_")


def seam(x: np.ndarray) -> float:
    """Jump at the loop point relative to the 99th percentile sample step."""
    mono = x.mean(axis=1)
    typical = float(np.percentile(np.abs(np.diff(mono)), 99)) + 1e-9
    return float(np.max(np.abs(x[0] - x[-1]))) / typical


def encode(x: np.ndarray, sr: int, path: str) -> None:
    ff = shutil.which("ffmpeg")
    fd, tmp = tempfile.mkstemp(suffix=".wav")
    os.close(fd)
    try:
        sf.write(tmp, x.astype(np.float32), sr, subtype="FLOAT")
        if ff:
            subprocess.run([ff, "-y", "-loglevel", "error", "-i", tmp, "-c:a", "libvorbis", "-q:a", str(QUALITY),
                            "-fflags", "+bitexact", "-flags:a", "+bitexact", "-serial_offset", "1",
                            "-map_metadata", "-1", path], check=True)
        else:
            sf.write(path, x.astype(np.float32), sr, format="OGG", subtype="VORBIS")
    finally:
        os.remove(tmp)


# --------------------------------------------------------------------------- analysis

KEYS = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
MAJOR = np.array([6.35, 2.23, 3.48, 2.33, 4.38, 4.09, 2.52, 5.19, 2.39, 3.66, 2.29, 2.88])
MINOR = np.array([6.33, 2.68, 3.52, 5.38, 2.60, 3.53, 2.54, 4.75, 3.98, 2.69, 3.34, 3.17])


def describe(x: np.ndarray, sr: int) -> dict:
    mono = x.mean(axis=1)
    hop = 512
    win = 2048
    n = (len(mono) - win) // hop
    frames = np.lib.stride_tricks.sliding_window_view(mono, win)[::hop][:n] * np.hanning(win)
    spec = np.abs(np.fft.rfft(frames, axis=1))
    freqs = np.fft.rfftfreq(win, 1 / sr)
    # tempo from the autocorrelation of spectral flux
    flux = np.maximum(np.diff(np.log1p(spec), axis=0), 0).sum(axis=1)
    flux -= flux.mean()
    ac = np.correlate(flux, flux, "full")[len(flux) - 1:]
    fps = sr / hop
    lags = np.arange(len(ac))
    bpm = 60 * fps / np.maximum(lags, 1)
    ok = (bpm >= 60) & (bpm <= 180)
    tempo = float(bpm[ok][np.argmax(ac[ok])])
    centroid = float((spec * freqs).sum() / (spec.sum() + 1e-12))
    # chroma -> key (Krumhansl profiles)
    chroma = np.zeros(12)
    band = (freqs > 60) & (freqs < 2000)
    pcs = (np.round(12 * np.log2(freqs[band] / 440.0)) + 9) % 12
    e = (spec[:, band] ** 2).sum(axis=0)
    for pc in range(12):
        chroma[pc] = e[pcs == pc].sum()
    best = (-1.0, "")
    for k in range(12):
        for prof, mode in ((MAJOR, "major"), (MINOR, "minor")):
            r = float(np.corrcoef(np.roll(prof, k), chroma)[0, 1])
            if r > best[0]:
                best = (r, f"{KEYS[k]} {mode}")
    st = []
    blk = 3 * sr
    for i in range(0, len(x) - blk, sr):
        st.append(dsp.lufs(x[i:i + blk]))
    st = np.array(st)
    return {"tempo": tempo, "centroid": centroid, "key": best[1], "lufs": dsp.lufs(x),
            "lra": float(np.percentile(st, 95) - np.percentile(st, 10)) if len(st) > 4 else 0.0,
            "onsets": float(np.mean(flux > flux.std() * 1.5) * fps)}


# --------------------------------------------------------------------------- main

def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--src", default=default_src(),
                    help="pack folder with loop/ + full/ (or Loop/ + 'No Loop/'); default: first of "
                    + ", ".join(CANDIDATES) + " that exists")
    ap.add_argument("--godot", default=GODOT, help="the godot/ project folder to populate")
    ap.add_argument("--analyze", action="store_true")
    a = ap.parse_args()
    if not os.path.isdir(a.src):
        print(f"Pack not found at {a.src} (expected loop/ and full/ with the purchased WAVs).")
        return 1
    out = os.path.join(a.godot, "assets", "audio", "licensed", "medieval")
    os.makedirs(out, exist_ok=True)
    # Self-protection: this folder is ignored by git even in a checkout whose
    # .gitignore predates the licensed-music rules.
    with open(os.path.join(out, ".gitignore"), "w", encoding="utf-8", newline="\n") as f:
        f.write("# Licensed INeedMusic.co tracks: never commit (see ../README.md).\n*\n")
    print(f"{'file':22} {'sec':>6} {'LUFS in':>7} {'gain':>6} {'TP out':>6} {'seam in':>7} {'seam out':>8}"
          + ("  tempo  centroid  key        LRA  onsets/s" if a.analyze else ""))
    for kind in ("loop", "full"):
        for wav in wavs(a.src, kind):
            x, sr = sf.read(wav, always_2d=True)
            dsp.SR = sr  # the dsp helpers read the module rate
            x = x - x.mean(axis=0)
            l_in = dsp.lufs(x)
            gain = TARGET_LUFS - l_in
            tp = dsp.true_peak_db(x) + gain
            if tp > CEILING_DBTP:
                gain -= tp - CEILING_DBTP
            y = x * dsp.undb(gain)
            name = f"{track_id(wav)}_{kind}.ogg"
            path = os.path.join(out, name)
            encode(y, sr, path)
            z, _ = sf.read(path, always_2d=True)
            line = (f"{name:22} {len(x) / sr:6.1f} {l_in:7.1f} {gain:+6.1f} {dsp.true_peak_db(z):6.1f}"
                    f" {seam(y):7.2f} {seam(z):8.2f}")
            if len(z) != len(y):
                line += f"  (length {len(z)} vs {len(y)})"
            if a.analyze:
                d = describe(y, sr)
                line += (f"  {d['tempo']:5.0f}  {d['centroid']:8.0f}  {d['key']:9} {d['lra']:4.1f}"
                         f"  {d['onsets']:6.2f}")
            print(line, flush=True)
    dsp.SR = 44100
    return 0


if __name__ == "__main__":
    sys.exit(main())
