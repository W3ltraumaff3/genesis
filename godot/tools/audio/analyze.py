"""Listen-proof the generated audio by analysis (docs/specs/audio.md §8).

    python godot/tools/audio/analyze.py [paths or dirs ...] [--png DIR] [--loops]

Prints per file: length, peak and true peak, integrated loudness (LUFS), a
loudness range estimate, DC offset, clipped samples, crest factor, stereo
correlation and the energy share per frequency band. With --loops it also
measures the seam of loop files (sample jump and level step at the wrap).
With --png it writes a spectrogram per file for visual inspection.
Exit code 1 if any hard check fails (clipping, DC, true peak over -0.5 dBFS).
"""
from __future__ import annotations

import argparse
import glob
import os
import sys

import numpy as np
import soundfile as sf

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import dsp  # noqa: E402

BANDS = [("sub", 20, 60), ("low", 60, 250), ("lowmid", 250, 1000), ("mid", 1000, 4000),
         ("high", 4000, 10000), ("air", 10000, 20000)]


def band_shares(x: np.ndarray, sr: int) -> dict:
    mono = x.mean(axis=1) if x.ndim == 2 else x
    seg = 1 << 15
    if len(mono) < seg:
        seg = 1 << int(np.log2(max(len(mono), 256)))
    win = np.hanning(seg)
    acc = np.zeros(seg // 2 + 1)
    for i in range(0, len(mono) - seg + 1, seg // 2):
        acc += np.abs(np.fft.rfft(mono[i:i + seg] * win)) ** 2
    f = np.fft.rfftfreq(seg, 1 / sr)
    tot = acc[(f >= 20)].sum() + 1e-20
    return {name: float(acc[(f >= lo) & (f < hi)].sum() / tot) for name, lo, hi in BANDS}


def short_term(x: np.ndarray) -> np.ndarray:
    """3 s short-term loudness every 1 s (for a loudness-range estimate)."""
    xs = x if x.ndim == 2 else x[:, None]
    y = dsp.k_weight(xs)
    pw = np.sum(y ** 2, axis=1)
    cs = np.concatenate([[0], np.cumsum(pw)])
    blk, hop = dsp.n_of(3.0), dsp.n_of(1.0)
    if len(pw) < blk:
        return np.array([])
    s = np.arange(0, len(pw) - blk + 1, hop)
    return -0.691 + 10 * np.log10((cs[s + blk] - cs[s]) / blk + 1e-12)


def analyze(path: str, loops: bool = False) -> dict:
    x, sr = sf.read(path, always_2d=True)
    assert sr == dsp.SR, f"{path}: sample rate {sr}"
    mono = x.mean(axis=1)
    peak = float(np.max(np.abs(x)))
    rms = float(np.sqrt(np.mean(x ** 2)))
    st = short_term(x)
    st = st[st > -70]
    r = {
        "file": os.path.relpath(path).replace("\\", "/"),
        "sec": len(x) / sr,
        "ch": x.shape[1],
        "peak": dsp.db(peak),
        "tp": dsp.true_peak_db(x),
        "lufs": dsp.lufs(x),
        "lra": float(np.percentile(st, 95) - np.percentile(st, 10)) if len(st) > 3 else 0.0,
        "dc": float(np.max(np.abs(x.mean(axis=0)))),
        "clip": int(np.sum(np.abs(x) >= 0.999)),
        "crest": dsp.db(peak) - dsp.db(rms),
        "corr": float(np.corrcoef(x[:, 0], x[:, 1])[0, 1]) if x.shape[1] == 2 else 1.0,
        "bands": band_shares(x, sr),
    }
    if loops:
        d = np.abs(np.diff(mono))
        typical = float(np.percentile(d, 99)) + 1e-9
        r["seam_jump"] = float(np.max(np.abs(x[0] - x[-1]))) / typical
        k = dsp.n_of(1.0)
        r["seam_step_db"] = abs(dsp.db(np.sqrt(np.mean(x[:k] ** 2))) - dsp.db(np.sqrt(np.mean(x[-k:] ** 2))))
    return r


def spectrogram_png(path: str, out_dir: str) -> None:
    import matplotlib
    matplotlib.use("Agg")
    import matplotlib.pyplot as plt
    x, sr = sf.read(path, always_2d=True)
    mono = x.mean(axis=1)
    fig, ax = plt.subplots(2, 1, figsize=(16, 7), gridspec_kw={"height_ratios": [3, 1]})
    ax[0].specgram(mono, NFFT=4096, Fs=sr, noverlap=3072, cmap="magma", vmin=-130, vmax=-20, scale="dB")
    ax[0].set_yscale("symlog", linthresh=200)
    ax[0].set_ylim(40, 16000)
    ax[0].set_title(os.path.basename(path))
    st = short_term(x)
    ax[1].plot(np.arange(len(st)), st)
    ax[1].set_ylabel("ST LUFS")
    ax[1].set_xlim(0, max(1, len(x) / sr))
    fig.tight_layout()
    os.makedirs(out_dir, exist_ok=True)
    fig.savefig(os.path.join(out_dir, os.path.basename(path) + ".png"), dpi=70)
    plt.close(fig)


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("paths", nargs="*")
    ap.add_argument("--png", default="")
    ap.add_argument("--loops", action="store_true")
    a = ap.parse_args()
    root = os.path.join(os.path.dirname(__file__), "..", "..", "assets", "audio")
    paths = a.paths or [root]
    files = []
    for p in paths:
        files += sorted(glob.glob(os.path.join(p, "**", "*.ogg"), recursive=True)) if os.path.isdir(p) else [p]
    bad = 0
    print(f"{'file':44} {'sec':>6} {'peak':>6} {'tp':>6} {'LUFS':>6} {'LRA':>5} {'crest':>5} {'corr':>5}"
          "  sub  low lmid  mid high  air" + ("  seam  step" if a.loops else ""))
    for f in files:
        r = analyze(f, a.loops)
        b = r["bands"]
        line = (f"{r['file'][-44:]:44} {r['sec']:6.1f} {r['peak']:6.1f} {r['tp']:6.1f} {r['lufs']:6.1f} {r['lra']:5.1f}"
                f" {r['crest']:5.1f} {r['corr']:5.2f} " + " ".join(f"{100 * b[k]:4.0f}" for k, _, _ in BANDS))
        if a.loops:
            line += f" {r['seam_jump']:5.2f} {r['seam_step_db']:5.2f}"
        flags = []
        if r["clip"]:
            flags.append(f"CLIP x{r['clip']}")
        if r["dc"] > 0.002:
            flags.append(f"DC {r['dc']:.4f}")
        if r["tp"] > -0.5:
            flags.append(f"TP {r['tp']:.1f}")
        if flags:
            bad += 1
            line += "  <-- " + ", ".join(flags)
        print(line)
        if a.png:
            spectrogram_png(f, a.png)
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
