"""Small deterministic DSP toolkit for the GENESIS audio generators.

Everything works on float64 numpy arrays at SR (44.1 kHz). Mono signals are
1-D arrays, stereo signals are (n, 2) arrays. Randomness only comes from
numpy Generators created with explicit seeds (see `rng`).

Used by gen_sfx.py, gen_ambience.py and gen_music.py (docs/specs/audio.md §7).
"""
from __future__ import annotations

import hashlib
import math
import os
import shutil
import subprocess
import tempfile

import numpy as np
from scipy import signal
from scipy.ndimage import minimum_filter1d, uniform_filter1d

SR = 44100
NOTE_NAMES = {"C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11}


# --------------------------------------------------------------------------- basics

def rng(seed: int | str) -> np.random.Generator:
    """A seeded generator. String seeds are hashed so names make stable seeds."""
    if isinstance(seed, str):
        seed = int.from_bytes(hashlib.sha256(seed.encode()).digest()[:8], "little")
    return np.random.default_rng(seed)


def n_of(seconds: float) -> int:
    return max(1, int(round(seconds * SR)))


def t_axis(n: int) -> np.ndarray:
    return np.arange(n) / SR


def midi(note: str) -> int:
    """'C4' -> 60, 'F#5' -> 78, 'Bb3' -> 58."""
    name = note[0].upper()
    rest = note[1:]
    acc = 0
    while rest and rest[0] in "#b":
        acc += 1 if rest[0] == "#" else -1
        rest = rest[1:]
    return 12 * (int(rest) + 1) + NOTE_NAMES[name] + acc


def hz(note: str | float | int) -> float:
    if isinstance(note, (int, float)):
        return float(note)
    return 440.0 * 2.0 ** ((midi(note) - 69) / 12.0)


def midi_hz(m: float) -> float:
    return 440.0 * 2.0 ** ((m - 69) / 12.0)


def db(x: float) -> float:
    return 20.0 * math.log10(max(x, 1e-12))


def undb(d: float) -> float:
    return 10.0 ** (d / 20.0)


# --------------------------------------------------------------------------- oscillators

def phase_of(freq, n: int, phase0: float = 0.0) -> np.ndarray:
    """Phase (radians) for a constant or per-sample frequency."""
    if np.isscalar(freq):
        return phase0 + 2.0 * np.pi * float(freq) * t_axis(n)
    f = np.asarray(freq, dtype=np.float64)
    return phase0 + 2.0 * np.pi * np.cumsum(f) / SR


def sine(freq, n: int, phase0: float = 0.0) -> np.ndarray:
    return np.sin(phase_of(freq, n, phase0))


def additive(freq, n: int, amps, ratios=None, decays=None, phases=None,
             max_hz: float = 16000.0) -> np.ndarray:
    """Sum of partials. ratios default to harmonics; decays are T60 seconds per
    partial (None = sustained). Partials above max_hz are skipped."""
    amps = list(amps)
    ratios = list(ratios) if ratios is not None else [k + 1 for k in range(len(amps))]
    t = t_axis(n)
    base = phase_of(freq, n)
    f0 = float(freq) if np.isscalar(freq) else float(np.max(freq))
    out = np.zeros(n)
    for i, (a, r) in enumerate(zip(amps, ratios)):
        if a == 0 or f0 * r > max_hz:
            continue
        ph = 0.0 if phases is None else phases[i]
        part = a * np.sin(base * r + ph)
        if decays is not None and decays[i] is not None:
            part *= np.exp(-6.9078 * t / decays[i])
        out += part
    return out


# --------------------------------------------------------------------------- envelopes

def env_adsr(n: int, a: float, d: float, s: float, r: float, hold: float | None = None) -> np.ndarray:
    """Linear attack, exponential-ish decay to sustain, release at `hold` seconds
    (default: n minus release)."""
    t = t_axis(n)
    if hold is None:
        hold = max(0.0, n / SR - r)
    e = np.where(t < a, t / max(a, 1e-6), s + (1 - s) * np.exp(-(t - a) / max(d, 1e-6) * 3.0))
    rel = np.clip((t - hold) / max(r, 1e-6), 0.0, 1.0)
    e = e * (1.0 - rel) ** 2
    return e


def env_perc(n: int, attack: float, t60: float) -> np.ndarray:
    t = t_axis(n)
    att = np.clip(t / max(attack, 1e-6), 0.0, 1.0)
    return att * np.exp(-6.9078 * t / t60)


def fade(x: np.ndarray, fin: float = 0.0, fout: float = 0.0) -> np.ndarray:
    y = x.copy()
    if fin > 0:
        k = min(len(y), n_of(fin))
        w = np.sin(np.linspace(0, np.pi / 2, k)) ** 2
        y[:k] = (y[:k].T * w).T
    if fout > 0:
        k = min(len(y), n_of(fout))
        w = np.cos(np.linspace(0, np.pi / 2, k)) ** 2
        y[-k:] = (y[-k:].T * w).T
    return y


def smooth_curve(points, n: int) -> np.ndarray:
    """Piecewise cosine-interpolated curve through (seconds, value) points."""
    pts = sorted(points)
    t = t_axis(n)
    out = np.full(n, pts[-1][1], dtype=np.float64)
    out[t < pts[0][0]] = pts[0][1]
    for (t0, v0), (t1, v1) in zip(pts, pts[1:]):
        m = (t >= t0) & (t < t1)
        u = (t[m] - t0) / max(t1 - t0, 1e-9)
        out[m] = v0 + (v1 - v0) * (0.5 - 0.5 * np.cos(np.pi * u))
    return out


def slow_noise(n: int, rate_hz: float, r: np.random.Generator, lo=0.0, hi=1.0) -> np.ndarray:
    """Smooth random modulation (values in lo..hi) changing about rate_hz times a second."""
    k = max(2, int(n / SR * rate_hz) + 3)
    pts = r.uniform(lo, hi, k)
    xs = np.linspace(0, n, k)
    return np.interp(np.arange(n), xs, pts) if k < 4 else _cos_interp(xs, pts, n)


def _cos_interp(xs, pts, n):
    idx = np.clip(np.searchsorted(xs, np.arange(n), side="right") - 1, 0, len(xs) - 2)
    u = (np.arange(n) - xs[idx]) / (xs[idx + 1] - xs[idx])
    u = 0.5 - 0.5 * np.cos(np.pi * u)
    return pts[idx] * (1 - u) + pts[idx + 1] * u


# --------------------------------------------------------------------------- noise

def white(n: int, r: np.random.Generator) -> np.ndarray:
    return r.standard_normal(n)


def pink(n: int, r: np.random.Generator) -> np.ndarray:
    """Pink noise (Paul Kellet's economy filter), unit-ish RMS."""
    b = [0.049922035, -0.095993537, 0.050612699, -0.004408786]
    a = [1, -2.494956002, 2.017265875, -0.522189400]
    y = signal.lfilter(b, a, r.standard_normal(n + 4000))[4000:]
    return y / (np.std(y) + 1e-12)


def brown(n: int, r: np.random.Generator) -> np.ndarray:
    y = signal.lfilter([1.0], [1.0, -0.995], r.standard_normal(n + 8000))[8000:]
    y = y - uniform_filter1d(y, 4001)
    return y / (np.std(y) + 1e-12)


# --------------------------------------------------------------------------- filters (RBJ biquads)

def _biquad(kind: str, f0: float, q: float = 0.7071, gain_db: float = 0.0):
    f0 = min(f0, SR * 0.45)
    w = 2 * np.pi * f0 / SR
    cw, sw = np.cos(w), np.sin(w)
    alpha = sw / (2 * q)
    A = 10 ** (gain_db / 40)
    if kind == "lp":
        b = [(1 - cw) / 2, 1 - cw, (1 - cw) / 2]
        a = [1 + alpha, -2 * cw, 1 - alpha]
    elif kind == "hp":
        b = [(1 + cw) / 2, -(1 + cw), (1 + cw) / 2]
        a = [1 + alpha, -2 * cw, 1 - alpha]
    elif kind == "bp":
        b = [alpha, 0, -alpha]
        a = [1 + alpha, -2 * cw, 1 - alpha]
    elif kind == "peak":
        b = [1 + alpha * A, -2 * cw, 1 - alpha * A]
        a = [1 + alpha / A, -2 * cw, 1 - alpha / A]
    elif kind == "lowshelf":
        sa = 2 * np.sqrt(A) * alpha
        b = [A * ((A + 1) - (A - 1) * cw + sa), 2 * A * ((A - 1) - (A + 1) * cw), A * ((A + 1) - (A - 1) * cw - sa)]
        a = [(A + 1) + (A - 1) * cw + sa, -2 * ((A - 1) + (A + 1) * cw), (A + 1) + (A - 1) * cw - sa]
    elif kind == "highshelf":
        sa = 2 * np.sqrt(A) * alpha
        b = [A * ((A + 1) + (A - 1) * cw + sa), -2 * A * ((A - 1) + (A + 1) * cw), A * ((A + 1) + (A - 1) * cw - sa)]
        a = [(A + 1) - (A - 1) * cw + sa, 2 * ((A - 1) - (A + 1) * cw), (A + 1) - (A - 1) * cw - sa]
    else:
        raise ValueError(kind)
    b = np.array(b) / a[0]
    a = np.array(a) / a[0]
    return b, a


def filt(x: np.ndarray, kind: str, f0: float, q: float = 0.7071, gain_db: float = 0.0) -> np.ndarray:
    b, a = _biquad(kind, f0, q, gain_db)
    return signal.lfilter(b, a, x, axis=0)


def lp(x, f0, q=0.7071):
    return filt(x, "lp", f0, q)


def hp(x, f0, q=0.7071):
    return filt(x, "hp", f0, q)


def bp(x, f0, q=1.0):
    return filt(x, "bp", f0, q)


def lp2(x, f0):
    """4th-order lowpass (two stacked biquads)."""
    return lp(lp(x, f0, 0.54), f0, 1.31)


def hp2(x, f0):
    return hp(hp(x, f0, 0.54), f0, 1.31)


def swept_bp(x: np.ndarray, centers: np.ndarray, q: float, block: int = 256) -> np.ndarray:
    """Band-pass with a slowly moving centre frequency (block-wise, state carried)."""
    out = np.zeros_like(x)
    zi = np.zeros(2)
    for i in range(0, len(x), block):
        c = float(centers[min(i + block // 2, len(centers) - 1)])
        b, a = _biquad("bp", c, q)
        out[i:i + block], zi = signal.lfilter(b, a, x[i:i + block], zi=zi)
    return out


def swept_lp(x: np.ndarray, cutoffs: np.ndarray, q: float = 0.7071, block: int = 256) -> np.ndarray:
    out = np.zeros_like(x)
    zi = np.zeros(2)
    for i in range(0, len(x), block):
        c = float(cutoffs[min(i + block // 2, len(cutoffs) - 1)])
        b, a = _biquad("lp", c, q)
        out[i:i + block], zi = signal.lfilter(b, a, x[i:i + block], zi=zi)
    return out


# --------------------------------------------------------------------------- space

def pan(x: np.ndarray, p: float | np.ndarray) -> np.ndarray:
    """Equal-power pan of a mono signal, p in -1 (left) .. 1 (right)."""
    ang = (np.asarray(p) + 1.0) * np.pi / 4.0
    return np.stack([x * np.cos(ang), x * np.sin(ang)], axis=-1)


def to_stereo(x: np.ndarray) -> np.ndarray:
    return x if x.ndim == 2 else np.stack([x, x], axis=-1) * 0.7071


def make_ir(seconds: float, seed: int | str, damp_hz: float = 6000.0, predelay: float = 0.012,
            early: int = 10) -> np.ndarray:
    """Stereo reverb impulse response: decorrelated noise tails whose high
    frequencies die faster (three bands with shorter T60s for higher bands),
    plus a few early reflections."""
    r = rng(seed)
    n = n_of(seconds)
    t = t_axis(n)
    chans = []
    for _ in range(2):
        nz = r.standard_normal(n)
        lo = lp(nz, 900) * np.exp(-6.9078 * t / seconds)
        mid = bp(nz, 2200, 0.7) * np.exp(-6.9078 * t / (seconds * 0.6))
        hi = hp(nz, 4000) * np.exp(-6.9078 * t / (seconds * 0.3))
        tail = lp(lo + mid * 0.8 + hi * 0.5, damp_hz)
        tail *= np.clip(t / 0.03, 0, 1)  # soft onset of the diffuse tail
        er = np.zeros(n)
        for _ in range(early):
            k = int(r.uniform(0.004, 0.06) * SR)
            er[k] += r.uniform(-1, 1) * 0.6 * np.exp(-k / SR / 0.05)
        ch = np.concatenate([np.zeros(n_of(predelay)), tail * 0.35 + er])[:n]
        chans.append(ch)
    ir = np.stack(chans, axis=-1)
    return ir / np.sqrt(np.sum(ir ** 2) / 2)


def reverb(x: np.ndarray, ir: np.ndarray, wet: float, dry: float = 1.0) -> np.ndarray:
    """Convolve (mono or stereo) x with a stereo IR; returns stereo, same length + IR tail."""
    xs = to_stereo(x)
    n = len(xs) + len(ir) - 1
    wet_sig = np.stack([signal.fftconvolve(xs[:, c], ir[:, c]) for c in range(2)], axis=-1)
    out = np.zeros((n, 2))
    out[:len(xs)] += xs * dry
    out += wet_sig * wet
    return out


def delay(x: np.ndarray, seconds: float, feedback: float, mix: float, damp: float = 4000.0) -> np.ndarray:
    """Simple feedback echo (mono or stereo), tail not extended."""
    d = n_of(seconds)
    y = x.copy()
    tap = x.copy()
    for k in range(1, 8):
        tap = lp(tap, damp) * feedback
        if np.max(np.abs(tap)) < 1e-4 or d * k >= len(x):
            break
        y[d * k:] += tap[:len(x) - d * k] * mix
    return y


# --------------------------------------------------------------------------- dynamics and loudness

def compress(x: np.ndarray, threshold_db: float, ratio: float, window: float = 0.05,
             release: float = 0.25, makeup_db: float = 0.0) -> np.ndarray:
    """Gentle RMS compressor (feed-forward, linked stereo)."""
    mono = x if x.ndim == 1 else np.mean(x, axis=1)
    pw = uniform_filter1d(mono ** 2, max(1, n_of(window)))
    lvl = 10 * np.log10(pw + 1e-12)
    over = np.maximum(lvl - threshold_db, 0.0)
    gain_db = -over * (1 - 1 / ratio)
    # smooth the gain (one pole) so it does not pump
    a = math.exp(-1.0 / (release * SR))
    g = signal.lfilter([1 - a], [1, -a], gain_db)
    g = undb_arr(g + makeup_db)
    return x * (g if x.ndim == 1 else g[:, None])


def undb_arr(d: np.ndarray) -> np.ndarray:
    return np.power(10.0, d / 20.0)


def limit(x: np.ndarray, ceiling_db: float = -1.0, lookahead: float = 0.005) -> np.ndarray:
    """Look-ahead brickwall limiter on sample peaks (stereo linked)."""
    ceil = undb(ceiling_db)
    peak = np.abs(x) if x.ndim == 1 else np.max(np.abs(x), axis=1)
    need = np.minimum(1.0, ceil / np.maximum(peak, 1e-12))
    w = max(1, n_of(lookahead)) * 2 + 1
    g = minimum_filter1d(need, w)
    g = uniform_filter1d(g, w)
    g = np.minimum(g, minimum_filter1d(need, 3))  # never exceed what is needed
    return x * (g if x.ndim == 1 else g[:, None])


def true_peak_db(x: np.ndarray) -> float:
    xs = x if x.ndim == 2 else x[:, None]
    up = signal.resample_poly(xs, 4, 1, axis=0)
    return db(float(np.max(np.abs(up))))


def k_weight(x: np.ndarray) -> np.ndarray:
    """ITU-R BS.1770 K-weighting (shelf + RLB high-pass) re-derived for SR
    (B. De Man's parametrisation of the 48 kHz reference filters)."""
    f0, g, q = 1681.974450955533, 3.999843853973347, 0.7071752369554196
    k = math.tan(math.pi * f0 / SR)
    vh = 10 ** (g / 20)
    vb = vh ** 0.4996667741545416
    a0 = 1 + k / q + k * k
    b = [(vh + vb * k / q + k * k) / a0, 2 * (k * k - vh) / a0, (vh - vb * k / q + k * k) / a0]
    a = [1.0, 2 * (k * k - 1) / a0, (1 - k / q + k * k) / a0]
    y = signal.lfilter(b, a, x, axis=0)
    f0, q = 38.13547087602444, 0.5003270373238773
    k = math.tan(math.pi * f0 / SR)
    a0 = 1 + k / q + k * k
    a = [1.0, 2 * (k * k - 1) / a0, (1 - k / q + k * k) / a0]
    return signal.lfilter([1.0, -2.0, 1.0], a, y, axis=0)


def lufs(x: np.ndarray) -> float:
    """Integrated loudness (BS.1770-4, gated)."""
    xs = x if x.ndim == 2 else x[:, None]
    y = k_weight(xs)
    blk = n_of(0.4)
    hop = n_of(0.1)
    if len(y) < blk:
        ms = np.mean(np.sum(y ** 2, axis=1)) if xs.shape[1] > 1 else np.mean(y ** 2)
        return -0.691 + 10 * math.log10(ms + 1e-12)
    pw = np.sum(y ** 2, axis=1)
    cs = np.concatenate([[0.0], np.cumsum(pw)])
    starts = np.arange(0, len(pw) - blk + 1, hop)
    z = (cs[starts + blk] - cs[starts]) / blk
    l_blk = -0.691 + 10 * np.log10(z + 1e-12)
    z = z[l_blk > -70]
    if len(z) == 0:
        return -70.0
    l_abs = -0.691 + 10 * np.log10(np.mean(z) + 1e-12)
    z2 = z[(-0.691 + 10 * np.log10(z + 1e-12)) > l_abs - 10]
    return -0.691 + 10 * math.log10(np.mean(z2) + 1e-12)


def master(x: np.ndarray, target_lufs: float, ceiling_db: float = -1.0, comp: bool = True) -> np.ndarray:
    """Remove DC, glue-compress gently, set loudness, limit to the ceiling."""
    y = hp(x, 22.0)
    if comp:
        y = compress(y, threshold_db=db(np.sqrt(np.mean(y ** 2))) + 6, ratio=1.8, window=0.08, release=0.4)
    for _ in range(3):  # limiter changes loudness a little; iterate
        y = y * undb(target_lufs - lufs(y))
        y = limit(y, ceiling_db - 0.3)
    return y


def normalize_peak(x: np.ndarray, peak_db: float) -> np.ndarray:
    y = x - np.mean(x, axis=0)
    p = np.max(np.abs(y))
    return y * (undb(peak_db) / p) if p > 0 else y


def loopify(x: np.ndarray, length: float, xfade: float) -> np.ndarray:
    """x must be at least length + xfade long; returns a seamless loop of
    `length` seconds (tail crossfaded into the head, equal power)."""
    n = n_of(length)
    k = n_of(xfade)
    assert len(x) >= n + k, "loopify needs length + xfade of material"
    out = x[:n].copy()
    u = np.linspace(0, 1, k)
    fi = np.sin(u * np.pi / 2)
    fo = np.cos(u * np.pi / 2)
    if x.ndim == 2:
        fi, fo = fi[:, None], fo[:, None]
    out[:k] = x[:k] * fi + x[n:n + k] * fo
    return out


def mix_at(buf: np.ndarray, x: np.ndarray, start: int, gain: float = 1.0) -> None:
    """Add x into buf at sample `start` (clipped to the buffer)."""
    if start >= len(buf) or start + len(x) <= 0:
        return
    s0 = max(0, start)
    s1 = min(len(buf), start + len(x))
    buf[s0:s1] += x[s0 - start:s1 - start] * gain


def mix_wrap(buf: np.ndarray, x: np.ndarray, start: int, gain: float = 1.0) -> None:
    """Add x into a loop buffer, wrapping around the end (for seamless loops)."""
    n = len(buf)
    start %= n
    pos = 0
    while pos < len(x):
        s = (start + pos) % n
        k = min(len(x) - pos, n - s)
        buf[s:s + k] += x[pos:pos + k] * gain
        pos += k


# --------------------------------------------------------------------------- output

def pcm_hash(x: np.ndarray) -> str:
    """SHA-256 of the 16-bit PCM the file is encoded from (determinism check)."""
    q = np.clip(np.round(x * 32767.0), -32768, 32767).astype("<i2")
    return hashlib.sha256(q.tobytes()).hexdigest()


def write_audio(path: str, x: np.ndarray, quality: float = 4.0) -> str:
    """Write OGG Vorbis (ffmpeg, bit-exact, deterministic). Falls back to
    soundfile's encoder (valid but not byte-stable) when ffmpeg is missing.
    Returns the PCM hash."""
    import soundfile as sf
    x = np.asarray(x, dtype=np.float64)
    peak = float(np.max(np.abs(x)))
    assert peak <= 1.0, f"{path}: clipping (peak {peak:.3f})"
    os.makedirs(os.path.dirname(path), exist_ok=True)
    ff = shutil.which("ffmpeg")
    if ff:
        fd, tmp = tempfile.mkstemp(suffix=".wav")
        os.close(fd)
        try:
            sf.write(tmp, x.astype(np.float32), SR, subtype="FLOAT")
            subprocess.run([ff, "-y", "-loglevel", "error", "-i", tmp, "-c:a", "libvorbis",
                            "-q:a", str(quality), "-fflags", "+bitexact", "-flags:a", "+bitexact",
                            "-serial_offset", "1", "-map_metadata", "-1", path], check=True)
        finally:
            os.remove(tmp)
    else:
        sf.write(path, x.astype(np.float32), SR, format="OGG", subtype="VORBIS")
    return pcm_hash(x)
