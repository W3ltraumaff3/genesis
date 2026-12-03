"""Synthesised instruments for the GENESIS music and stingers.

Each function renders one note (mono float64 array, peak around `vel`) and is
fully deterministic for the same arguments and seed. Shared by gen_music.py
and gen_sfx.py.
"""
from __future__ import annotations

import numpy as np

import dsp
from dsp import SR, n_of, t_axis


def _phases(seed, k):
    return dsp.rng(seed).uniform(0, 2 * np.pi, k)


def harp(f: float, vel: float = 0.6, seed: int = 0, bright: float = 1.0, ring: float | None = None,
         damp: float | None = None) -> np.ndarray:
    """Plucked harp / lyre: additive partials with pluck-position spectrum and
    faster decay for upper partials, slight inharmonicity, soft finger noise."""
    t60 = 4.2 * (196.0 / f) ** 0.45 if ring is None else ring
    t60 = float(np.clip(t60, 0.9, 6.0))
    n = n_of(min(t60 * 0.9, 6.0) + 0.05)
    t = t_axis(n)
    K = 14
    ph = _phases(("harp", seed, round(f, 3)).__repr__(), K)
    out = np.zeros(n)
    pos = 0.2  # pluck position along the string
    for k in range(1, K + 1):
        fk = f * k * np.sqrt(1 + 0.00012 * k * k)
        if fk > 15000:
            break
        a = abs(np.sin(np.pi * k * pos)) / k ** (1.45 - 0.25 * (bright - 1.0))
        dk = t60 / (1.0 + 0.45 * (k - 1) ** 1.15)
        out += a * np.sin(2 * np.pi * fk * t + ph[k - 1]) * np.exp(-6.9078 * t / dk)
    att = np.clip(t / 0.004, 0, 1)
    out *= att
    nz = dsp.rng(("harpnz", seed).__repr__()).standard_normal(n_of(0.012))
    nz = dsp.bp(nz, min(f * 4, 6000), 1.2) * np.exp(-t[:len(nz)] / 0.003) * 0.08
    out[:len(nz)] += nz
    out = dsp.lp(out, 7000)
    out = out / (np.max(np.abs(out)) + 1e-12) * vel
    if damp is not None and damp < len(out) / SR:
        # the player lays a hand on the string: quick release, then cut
        out *= np.where(t < damp, 1.0, np.exp(-(t - damp) / 0.12))
        out = out[:n_of(damp + 0.6)]
    return out


def lute(f: float, vel: float = 0.6, seed: int = 0, dur: float = 1.2) -> np.ndarray:
    """Plucked lute / guitar-ish: brighter attack, shorter ring, wooden body."""
    t60 = float(np.clip(1.9 * (196.0 / f) ** 0.35, 0.6, 2.5))
    n = n_of(min(t60, dur + 0.25) + 0.05)
    t = t_axis(n)
    ph = _phases(("lute", seed, round(f, 3)).__repr__(), 16)
    out = np.zeros(n)
    for k in range(1, 17):
        fk = f * k * np.sqrt(1 + 0.0002 * k * k)
        if fk > 12000:
            break
        a = abs(np.sin(np.pi * k * 0.13)) / k ** 1.2
        dk = t60 / (1.0 + 0.7 * (k - 1))
        out += a * np.sin(2 * np.pi * fk * t + ph[k - 1]) * np.exp(-6.9078 * t / dk)
    out *= np.clip(t / 0.003, 0, 1)
    # damp after the note's duration (a lute player stops the string)
    damp_at = dur
    out *= np.where(t < damp_at, 1.0, np.exp(-(t - damp_at) / 0.06))
    out = dsp.filt(out, "peak", 220, 1.2, 4.0)
    out = dsp.filt(out, "peak", 480, 1.5, 2.5)
    out = dsp.lp(out, 5500)
    return out / (np.max(np.abs(out)) + 1e-12) * vel


def flute(f: float, dur: float, vel: float = 0.5, seed: int = 0, vib: float = 0.0045,
          attack: float = 0.07, release: float = 0.16, breath: float = 0.06) -> np.ndarray:
    """Breathy wooden flute: near-sine with weak upper harmonics, delayed
    vibrato, breath noise around the fundamental and a soft chiff."""
    n = n_of(dur + release)
    t = t_axis(n)
    r = dsp.rng(("flute", seed, round(f, 3), round(dur, 3)).__repr__())
    vib_env = np.clip((t - 0.22) / 0.35, 0, 1)
    rate = 5.0 + r.uniform(-0.3, 0.3)
    fm = f * (1 + vib * vib_env * np.sin(2 * np.pi * rate * t + r.uniform(0, 6.28)))
    fm *= 1 + 0.002 * np.exp(-t / 0.04) * -1  # tiny scoop up into the note
    base = dsp.phase_of(fm, n)
    tone = (np.sin(base) + 0.32 * np.sin(2 * base + 0.3) + 0.16 * np.sin(3 * base + 1.1)
            + 0.07 * np.sin(4 * base + 2.0) + 0.035 * np.sin(5 * base + 0.7) + 0.015 * np.sin(6 * base + 2.9))
    nz = r.standard_normal(n)
    br = dsp.bp(nz, f, 3.0) * 1.4 + dsp.bp(nz, f * 2, 2.0) * 0.6 + dsp.hp(nz, 3000) * 0.08
    amp = dsp.env_adsr(n, attack, 0.3, 0.85, release, hold=dur)
    swell = 1.0 + 0.08 * np.sin(np.pi * np.clip(t / max(dur, 1e-3), 0, 1))
    chiff = dsp.bp(nz, f * 3, 1.5) * np.exp(-t / 0.02) * 0.5
    out = (tone + br * breath * (1 + 0.5 * vib_env)) * amp * swell + chiff * np.clip(t / 0.005, 0, 1)
    out = dsp.lp(out, 6000)
    return out / (np.max(np.abs(out)) + 1e-12) * vel


def pad(freqs, dur: float, vel: float = 0.4, seed: int = 0, attack: float = 1.2, release: float = 1.8,
        cutoff: float = 1800.0, voices: int = 3, detune_cents: float = 7.0) -> np.ndarray:
    """Warm string/choir pad: detuned band-limited saw-ish voices through a
    gentle low-pass, slow swell. Returns stereo (n, 2)."""
    n = n_of(dur + release)
    t = t_axis(n)
    out = np.zeros((n, 2))
    r = dsp.rng(("pad", seed, tuple(round(x, 2) for x in freqs), round(dur, 2)).__repr__())
    for f in freqs:
        for v in range(voices):
            cents = (v - (voices - 1) / 2) * detune_cents + r.uniform(-1.5, 1.5)
            fv = f * 2 ** (cents / 1200)
            drift = fv * (1 + 0.0015 * dsp.slow_noise(n, 0.3, r, -1, 1))
            base = dsp.phase_of(drift, n, r.uniform(0, 6.28))
            sig = np.zeros(n)
            for k in range(1, 13):
                if fv * k > cutoff * 2.2:
                    break
                roll = 1.0 / (1 + (fv * k / cutoff) ** 4)
                sig += np.sin(k * base) / k * roll
            p = (v - (voices - 1) / 2) / max(1, voices - 1) * 0.8
            out += dsp.pan(sig, p)
    amp = dsp.env_adsr(n, attack, 1.0, 0.9, release, hold=dur)
    shimmer = 1 + 0.06 * np.sin(2 * np.pi * 0.23 * t + r.uniform(0, 6.28))
    out *= (amp * shimmer)[:, None]
    out = dsp.lp(out, cutoff * 1.4)
    return out / (np.max(np.abs(out)) + 1e-12) * vel


def bass(f: float, dur: float, vel: float = 0.6, seed: int = 0) -> np.ndarray:
    """Soft plucked upright bass."""
    n = n_of(dur + 0.25)
    t = t_axis(n)
    ph = _phases(("bass", seed, round(f, 3)).__repr__(), 8)
    out = np.zeros(n)
    amps = [1.0, 0.55, 0.3, 0.16, 0.08, 0.04]
    for k, a in enumerate(amps, start=1):
        out += a * np.sin(2 * np.pi * f * k * t + ph[k - 1]) * np.exp(-6.9078 * t / (2.2 / k ** 0.7))
    out *= np.clip(t / 0.008, 0, 1)
    out *= np.where(t < dur, 1.0, np.exp(-(t - dur) / 0.07))
    out = dsp.lp(out, 1200)
    return out / (np.max(np.abs(out)) + 1e-12) * vel


def cello(f: float, dur: float, vel: float = 0.5, seed: int = 0) -> np.ndarray:
    """Bowed low string, soft: slow attack, slight vibrato, rich but filtered."""
    n = n_of(dur + 0.5)
    t = t_axis(n)
    r = dsp.rng(("cello", seed, round(f, 3)).__repr__())
    fm = f * (1 + 0.003 * np.clip((t - 0.3) / 0.4, 0, 1) * np.sin(2 * np.pi * 5.2 * t))
    base = dsp.phase_of(fm, n, r.uniform(0, 6))
    sig = sum(np.sin(k * base) / k ** 1.1 for k in range(1, 12) if f * k < 5000)
    sig += dsp.bp(r.standard_normal(n), f * 3, 2) * 0.05
    amp = dsp.env_adsr(n, 0.25, 0.5, 0.9, 0.45, hold=dur)
    out = dsp.lp(sig * amp, 1600)
    out = dsp.filt(out, "peak", 300, 1.0, 3.0)
    return out / (np.max(np.abs(out)) + 1e-12) * vel


BELL_RATIOS = [0.5, 1.0, 1.183, 1.506, 2.0, 2.514, 2.662, 3.011, 4.166, 5.433]
BELL_AMPS = [0.55, 0.8, 0.5, 0.3, 0.6, 0.25, 0.2, 0.18, 0.12, 0.08]
BELL_T60 = [9.0, 6.0, 4.5, 3.5, 3.0, 2.2, 2.0, 1.6, 1.1, 0.8]


def bell(f: float, vel: float = 0.6, seed: int = 0, length: float = 6.0, t60_scale: float = 1.0) -> np.ndarray:
    """Church bell (strike note f): hum, prime, minor third, fifth, nominal...
    with slow beating pairs and a metallic strike transient."""
    n = n_of(length)
    t = t_axis(n)
    r = dsp.rng(("bell", seed, round(f, 3)).__repr__())
    out = np.zeros(n)
    for ratio, a, d in zip(BELL_RATIOS, BELL_AMPS, BELL_T60):
        fk = f * ratio
        if fk > 15000:
            continue
        beat = 1 + 0.25 * np.sin(2 * np.pi * r.uniform(0.3, 1.4) * t + r.uniform(0, 6))
        out += a * beat * np.sin(2 * np.pi * fk * t + r.uniform(0, 6.28)) * np.exp(-6.9078 * t / (d * t60_scale))
    strike = dsp.bp(r.standard_normal(n_of(0.03)), f * 6, 1.0) * np.exp(-t_axis(n_of(0.03)) / 0.006)
    out[:len(strike)] += strike * 0.4
    out *= np.clip(t / 0.002, 0, 1)
    out = dsp.fade(out, 0, min(1.0, length * 0.2))
    return out / (np.max(np.abs(out)) + 1e-12) * vel


def celesta(f: float, vel: float = 0.5, seed: int = 0, t60: float = 2.2) -> np.ndarray:
    """Music box / celesta tine: pure fundamental, weak inharmonic upper modes."""
    n = n_of(t60 * 0.9)
    t = t_axis(n)
    ph = _phases(("cel", seed, round(f, 3)).__repr__(), 4)
    out = (np.sin(2 * np.pi * f * t + ph[0]) * np.exp(-6.9078 * t / t60)
           + 0.25 * np.sin(2 * np.pi * f * 2.0 * t + ph[1]) * np.exp(-6.9078 * t / (t60 * 0.4))
           + 0.12 * np.sin(2 * np.pi * f * 5.4 * t + ph[2]) * np.exp(-6.9078 * t / (t60 * 0.12))
           + 0.05 * np.sin(2 * np.pi * f * 8.93 * t + ph[3]) * np.exp(-6.9078 * t / (t60 * 0.06)))
    out *= np.clip(t / 0.0015, 0, 1)
    return out / (np.max(np.abs(out)) + 1e-12) * vel


def horn(f: float, dur: float, vel: float = 0.6, seed: int = 0, attack: float = 0.06) -> np.ndarray:
    """Soft natural horn: brightness follows loudness (upper harmonics bloom
    with the envelope), a small pitch scoop at the start."""
    n = n_of(dur + 0.3)
    t = t_axis(n)
    r = dsp.rng(("horn", seed, round(f, 3)).__repr__())
    amp = dsp.env_adsr(n, attack, 0.25, 0.8, 0.25, hold=dur)
    fm = f * (1 - 0.012 * np.exp(-t / 0.03)) * (1 + 0.002 * np.sin(2 * np.pi * 4.8 * t) * np.clip((t - 0.3) * 2, 0, 1))
    base = dsp.phase_of(fm, n, r.uniform(0, 6))
    out = np.zeros(n)
    for k in range(1, 14):
        if f * k > 8000:
            break
        out += np.sin(k * base) * (amp ** (1 + 0.45 * (k - 1))) / k ** 0.9
    out = dsp.filt(out, "peak", 500, 0.8, 3.0)
    out = dsp.lp(out, 3500)
    return out / (np.max(np.abs(out)) + 1e-12) * vel


def frame_drum(vel: float = 0.6, seed: int = 0, pitch: float = 95.0, muffle: float = 1.0) -> np.ndarray:
    """Bodhran / frame drum: pitch-dropping membrane plus skin noise."""
    n = n_of(0.6)
    t = t_axis(n)
    r = dsp.rng(("drum", seed).__repr__())
    f = pitch * (1 + 0.6 * np.exp(-t / 0.02))
    body = np.sin(dsp.phase_of(f, n)) * np.exp(-t / (0.16 * muffle))
    body += 0.3 * np.sin(dsp.phase_of(f * 1.59, n)) * np.exp(-t / 0.06)
    skin = dsp.bp(r.standard_normal(n), 900, 0.8) * np.exp(-t / 0.018) * 0.35
    out = body + skin
    out *= np.clip(t / 0.001, 0, 1)
    return out / (np.max(np.abs(out)) + 1e-12) * vel


def shaker(vel: float = 0.3, seed: int = 0, length: float = 0.09) -> np.ndarray:
    n = n_of(length + 0.03)
    t = t_axis(n)
    r = dsp.rng(("shaker", seed).__repr__())
    env = np.clip(t / (length * 0.45), 0, 1) ** 2 * np.exp(-np.clip(t - length * 0.45, 0, None) / (length * 0.25))
    out = dsp.bp(r.standard_normal(n), 7500, 0.9) * env
    return out / (np.max(np.abs(out)) + 1e-12) * vel


def tambourine(vel: float = 0.3, seed: int = 0) -> np.ndarray:
    n = n_of(0.35)
    t = t_axis(n)
    r = dsp.rng(("tamb", seed).__repr__())
    out = np.zeros(n)
    for _ in range(6):
        f = r.uniform(6500, 11000)
        d = int(r.uniform(0, 0.012) * SR)
        part = np.sin(2 * np.pi * f * t[:n - d]) * np.exp(-t[:n - d] / 0.07)
        out[d:] += part * r.uniform(0.5, 1)
    out += dsp.hp(r.standard_normal(n), 5000) * np.exp(-t / 0.03) * 0.6
    return out / (np.max(np.abs(out)) + 1e-12) * vel


def choir(freqs, dur: float, vel: float = 0.4, seed: int = 0, vowel: str = "a", attack: float = 0.6) -> np.ndarray:
    """Soft 'aah'/'ooh' choir: glottal-ish pulse trains through vowel formants. Stereo."""
    forms = {"a": [(800, 80, 1.0), (1150, 90, 0.5), (2900, 120, 0.25)],
             "o": [(450, 70, 1.0), (800, 80, 0.4), (2830, 100, 0.12)],
             "u": [(325, 50, 1.0), (700, 60, 0.25), (2530, 170, 0.08)]}[vowel]
    n = n_of(dur + 1.0)
    t = t_axis(n)
    r = dsp.rng(("choir", seed, tuple(round(x, 2) for x in freqs)).__repr__())
    out = np.zeros((n, 2))
    for f in freqs:
        for v in range(3):
            fv = f * 2 ** (r.uniform(-9, 9) / 1200) * (1 + 0.004 * np.sin(2 * np.pi * r.uniform(4.5, 5.5) * t + r.uniform(0, 6)))
            base = dsp.phase_of(fv, n, r.uniform(0, 6))
            src = sum(np.sin(k * base) / k ** 0.8 for k in range(1, 40) if f * k < 7000)
            src += r.standard_normal(n) * 0.15
            voice = sum(dsp.bp(src, fc, fc / bw) * g for fc, bw, g in forms)
            out += dsp.pan(voice, r.uniform(-0.6, 0.6))
    amp = dsp.env_adsr(n, attack, 0.8, 0.9, 0.9, hold=dur)
    out *= amp[:, None]
    return out / (np.max(np.abs(out)) + 1e-12) * vel
