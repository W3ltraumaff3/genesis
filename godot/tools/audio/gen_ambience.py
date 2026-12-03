"""Render the GENESIS ambience loops (docs/specs/audio.md §7.2).

    python godot/tools/audio/gen_ambience.py [--only day,night] [--out DIR]

Seamless stereo loops built from synthesised nature: wind and water from
shaped noise, birds from gliding whistles, crickets from pulsed tones, an owl,
distant village life (formant-filtered babble, hammering, an anvil). Continuous
beds are rendered longer and crossfaded into themselves; discrete events are
placed into the loop buffer with wrap-around, including their reverb tails.
"""
from __future__ import annotations

import argparse
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import dsp  # noqa: E402
import gen_sfx  # noqa: E402
from dsp import SR, n_of, t_axis  # noqa: E402

OUT = os.path.normpath(os.path.join(os.path.dirname(__file__), "..", "..", "assets", "audio", "ambience"))
XF = 3.0  # seconds of crossfade for continuous beds


def bed(L: float, fn) -> np.ndarray:
    """Render a continuous stereo bed of L + XF seconds and loop it."""
    return dsp.loopify(fn(L + XF), L, XF)


def wrap_tail(y: np.ndarray, n: int) -> np.ndarray:
    """Fold everything past n samples back onto the start (circular buffer)."""
    out = y[:n].copy()
    pos = n
    while pos < len(y):
        k = min(n, len(y) - pos)
        out[:k] += y[pos:pos + k]
        pos += k
    return out


def events_with_space(ev: np.ndarray, n: int, ir_s: float, wet: float, seed: str) -> np.ndarray:
    ir = dsp.make_ir(ir_s, seed, damp_hz=4500)
    return wrap_tail(dsp.reverb(ev, ir, wet), n)


def place(buf: np.ndarray, x: np.ndarray, t: float, pan: float, gain: float) -> None:
    dsp.mix_wrap(buf, dsp.pan(x, pan), n_of(t), gain)


def distant(x: np.ndarray, dist: float) -> np.ndarray:
    """Air absorption: farther sounds lose highs (dist 0..1)."""
    return dsp.lp(x, 12000 * (1 - dist) + 1800 * dist)


def gusts(n: int, r, rate=0.08, lo=0.25, hi=1.0) -> np.ndarray:
    g = dsp.slow_noise(n, rate, r, lo, hi)
    return g * (0.85 + 0.15 * dsp.slow_noise(n, rate * 6, r))


def breeze(sec: float, r, level=1.0, low=180, high=1400) -> np.ndarray:
    n = n_of(sec)
    g = gusts(n, r)
    chans = []
    for _ in range(2):
        x = dsp.pink(n, r)
        x = dsp.lp(dsp.hp(x, low), high) * g
        x += dsp.hp(r.standard_normal(n), 2500) * 0.06 * g ** 3  # grass rustle on the gusts
        chans.append(x)
    return np.stack(chans, axis=-1) * level


# --------------------------------------------------------------------------- birds

def whistle(r, f_points, dur, harm=0.08):
    n = n_of(dur)
    f = dsp.smooth_curve([(k * dur / (len(f_points) - 1), fp) for k, fp in enumerate(f_points)], n)
    ph = dsp.phase_of(f, n)
    env = np.sin(np.pi * np.linspace(0, 1, n)) ** 0.7
    return (np.sin(ph) + harm * np.sin(2 * ph)) * env


def bird_warbler(r):
    """Little 'tsee-tsee-tsee' falling whistles."""
    out = np.zeros(n_of(1.2))
    t = 0.0
    base = r.uniform(4000, 5600)
    for _ in range(int(r.integers(3, 6))):
        w = whistle(r, [base * 1.1, base * 0.85], r.uniform(0.05, 0.08))
        dsp.mix_at(out, w, n_of(t))
        t += r.uniform(0.11, 0.15)
    return out


def bird_blackbird(r):
    """A flutey phrase of gliding notes, ending in a short twitter."""
    out = np.zeros(n_of(2.4))
    t = 0.0
    for _ in range(int(r.integers(4, 8))):
        f0 = r.uniform(1700, 3200)
        pts = [f0, f0 * r.uniform(0.9, 1.25), f0 * r.uniform(0.8, 1.15)]
        d = r.uniform(0.09, 0.22)
        dsp.mix_at(out, whistle(r, pts, d, harm=0.12) * r.uniform(0.6, 1.0), n_of(t))
        t += d + r.uniform(0.02, 0.08)
    for _ in range(int(r.integers(3, 7))):
        f0 = r.uniform(4500, 6500)
        dsp.mix_at(out, whistle(r, [f0, f0 * 1.3, f0 * 0.9], 0.03) * 0.4, n_of(t))
        t += 0.04
    return out


def bird_chaffinch(r):
    """An accelerating, falling trill with a flourish."""
    out = np.zeros(n_of(2.2))
    t = 0.0
    f = r.uniform(5200, 6200)
    gap = 0.11
    for _ in range(int(r.integers(9, 14))):
        dsp.mix_at(out, whistle(r, [f * 1.15, f * 0.9], 0.045) * 0.8, n_of(t))
        t += gap
        gap *= 0.94
        f *= 0.975
    dsp.mix_at(out, whistle(r, [f * 0.8, f * 1.3, f * 0.7], 0.18), n_of(t + 0.03))
    return out


def cuckoo(r):
    out = np.zeros(n_of(1.2))
    for i, (f, t) in enumerate(((690, 0.0), (560, 0.38))):
        n = n_of(0.3)
        ph = dsp.phase_of(f * (1 - 0.03 * np.linspace(0, 1, n)), n)
        tone = (np.sin(ph) + 0.12 * np.sin(2 * ph)) * dsp.env_adsr(n, 0.03, 0.1, 0.8, 0.12)
        dsp.mix_at(out, tone, n_of(t))
    return out


def bee_flyby(r, sec=4.0):
    n = n_of(sec)
    t = t_axis(n)
    f = 215 * (1 + 0.04 * np.sin(2 * np.pi * 0.7 * t)) * (1 + 0.02 * np.tanh((t - sec / 2) * 2))  # doppler-ish
    ph = dsp.phase_of(f, n)
    buzz = sum(np.sin(k * ph) / k for k in range(1, 18))
    buzz = dsp.bp(buzz, 900, 0.6) * (1 + 0.3 * np.sin(2 * np.pi * 31 * t))
    env = np.exp(-((t - sec / 2) / (sec / 5)) ** 2)
    return buzz * env, np.linspace(-0.8, 0.8, n)


def amb_day(L: float, seed="day") -> np.ndarray:
    r = dsp.rng(seed)
    out = bed(L, lambda s: breeze(s, r, 0.22))
    n = len(out)
    ev = np.zeros((n, 2))
    kinds = [bird_warbler, bird_blackbird, bird_chaffinch]
    t = 0.5
    while t < L:
        k = kinds[int(r.integers(0, len(kinds)))]
        dist = r.uniform(0.1, 0.9)
        x = distant(k(r), dist)
        place(ev, x, t, r.uniform(-0.9, 0.9), 0.4 * (1 - 0.6 * dist))
        t += r.uniform(1.2, 3.8)
    for t in (L * 0.27, L * 0.71):
        place(ev, distant(cuckoo(r), 0.8), t, r.uniform(-0.7, 0.7), 0.12)
    bz, pn = bee_flyby(r)
    dsp.mix_wrap(ev, dsp.pan(bz, pn) * 0.05, n_of(L * 0.45))
    return out + events_with_space(ev, n, 1.4, 0.35, "meadow")


# --------------------------------------------------------------------------- water

def bubbles(sec: float, r, rate: float, fmin=300, fmax=2600, level=1.0) -> np.ndarray:
    """Brook: many small resonating bubbles (rising pitch, fast decay)."""
    n = n_of(sec)
    out = np.zeros((n, 2))
    count = int(sec * rate)
    for _ in range(count):
        f0 = float(np.exp(r.uniform(np.log(fmin), np.log(fmax))))
        d = float(np.clip(0.6 / f0 * 30, 0.012, 0.06))
        m = n_of(d)
        tt = t_axis(m)
        f = f0 * (1 + 1.6 * tt / d)
        b = np.sin(dsp.phase_of(f, m)) * np.exp(-tt / (d * 0.35)) * np.clip(tt / 0.0015, 0, 1)
        amp = r.uniform(0.2, 1.0) ** 2 * (500 / f0) ** 0.3
        dsp.mix_at(out, dsp.pan(b * amp, r.uniform(-0.8, 0.8)), int(r.uniform(0, n)))
    return out * level


def amb_river(L: float, seed="river") -> np.ndarray:
    r = dsp.rng(seed)

    def rush(s):
        n = n_of(s)
        g = gusts(n, r, rate=0.25, lo=0.6, hi=1.0)
        ch = []
        for _ in range(2):
            x = dsp.pink(n, r)
            x = dsp.lp(dsp.hp(x, 250), 3500) * g * 0.5 + dsp.hp(dsp.lp(dsp.brown(n, r), 300), 70) * 0.1
            ch.append(x)
        return np.stack(ch, -1) + bubbles(s, r, 160, level=0.25) + bubbles(s, r, 30, 900, 4000, level=0.12)
    out = bed(L, rush)
    ir = dsp.make_ir(0.8, "brook")
    return wrap_tail(dsp.reverb(out, ir, 0.2), len(out))


# --------------------------------------------------------------------------- night

def cricket(r, sec: float, carrier: float, period: float, pulses: int) -> np.ndarray:
    n = n_of(sec)
    out = np.zeros(n)
    tone_n = n_of(0.016)
    tt = t_axis(tone_n)
    pulse = np.sin(2 * np.pi * carrier * tt) * np.sin(np.pi * tt / tt[-1]) ** 2
    t = r.uniform(0, period)
    while t < sec:
        for p in range(pulses):
            dsp.mix_wrap(out, pulse * (0.8 + 0.2 * r.uniform()), n_of(t + p * 0.03))
        t += period * r.uniform(0.92, 1.08)
    return out


def owl(r) -> np.ndarray:
    """Tawny owl: 'hooo ... hu, hu-hoo-oo-oo'."""
    out = np.zeros(n_of(4.5))

    def hoot(f, d, wobble=0.0):
        n = n_of(d)
        tt = t_axis(n)
        fr = f * (1 + 0.04 * np.exp(-tt / 0.08)) * (1 - 0.05 * tt / d) * (1 + wobble * np.sin(2 * np.pi * 9 * tt))
        ph = dsp.phase_of(fr, n)
        x = np.sin(ph) + 0.15 * np.sin(2 * ph) + 0.05 * np.sin(3 * ph)
        x += dsp.bp(r.standard_normal(n), f * 2, 2) * 0.05
        return x * dsp.env_adsr(n, 0.05, 0.2, 0.8, d * 0.4)
    dsp.mix_at(out, hoot(420, 0.75), 0)
    dsp.mix_at(out, hoot(400, 0.12), n_of(2.6))
    dsp.mix_at(out, hoot(430, 1.1, wobble=0.03), n_of(3.0))
    return out


def amb_night(L: float, seed="night") -> np.ndarray:
    r = dsp.rng(seed)
    out = bed(L, lambda s: breeze(s, r, 0.16, 120, 900))
    n = len(out)
    ev = np.zeros((n, 2))
    # crickets: each a loop-length pattern (wrapped) so the loop stays seamless
    for i in range(6):
        carrier = r.uniform(4100, 4900)
        c = cricket(r, L, carrier, r.uniform(0.55, 0.9), int(r.integers(3, 5)))
        dist = r.uniform(0.2, 0.9)
        dsp.mix_wrap(ev, dsp.pan(distant(c, dist), r.uniform(-0.9, 0.9)), 0, 0.05 * (1 - 0.6 * dist))
    # a distant cricket chorus: noise at the carrier, pulsing
    m = n_of(L + XF)
    tt = t_axis(m)
    chorus = np.stack([dsp.bp(r.standard_normal(m), 4400, 6) for _ in range(2)], -1)
    chorus *= (0.6 + 0.4 * np.abs(np.sin(2 * np.pi * 14 * tt)))[:, None] * 0.04
    out += dsp.loopify(chorus, L, XF)
    for t in (L * 0.18, L * 0.62):
        place(ev, distant(owl(r), 0.5), t, r.uniform(-0.6, 0.6), 0.16)
    return out + events_with_space(ev, n, 2.2, 0.4, "nightwood")


# --------------------------------------------------------------------------- village

VOWELS = [(730, 1090, 2440), (530, 1840, 2480), (270, 2290, 3010), (570, 840, 2410), (300, 870, 2240),
          (660, 1720, 2410), (440, 1020, 2240)]


def babble_voice(r, sec: float) -> np.ndarray:
    """One distant speaker: syllables with pitch contour and vowel formants."""
    n = n_of(sec)
    f0 = r.uniform(105, 230)
    pitch = f0 * (1 + 0.12 * dsp.slow_noise(n, 2.0, r, -1, 1))
    ph = dsp.phase_of(pitch, n)
    src = sum(np.sin(k * ph) / k for k in range(1, 30))
    out = np.zeros(n)
    t = r.uniform(0, 0.5)
    while t < sec - 0.3:
        talk = r.uniform(1.0, 3.5)  # a phrase, then a pause
        end = min(sec - 0.3, t + talk)
        while t < end:
            d = r.uniform(0.12, 0.28)
            a, b = n_of(t), min(n, n_of(t + d))
            v = VOWELS[int(r.integers(0, len(VOWELS)))]
            seg = src[a:b]
            syl = dsp.bp(seg, v[0], 4) + dsp.bp(seg, v[1], 6) * 0.5 + dsp.bp(seg, v[2], 8) * 0.2
            syl *= np.sin(np.pi * np.linspace(0, 1, b - a)) ** 0.8
            out[a:b] += syl
            out[a:min(n, a + n_of(0.03))] += dsp.hp(r.standard_normal(min(n, a + n_of(0.03)) - a), 2500) * 0.08
            t += d + r.uniform(0.0, 0.05)
        t = end + r.uniform(0.4, 2.0)
    return out / (np.max(np.abs(out)) + 1e-9)


def anvil(r):
    x = gen_sfx.modal(np.array([1180, 2950, 4420, 6100]) * r.uniform(0.97, 1.03), [1, 0.6, 0.35, 0.2],
                      [0.35, 0.2, 0.12, 0.06], 0.9, r)
    return x / np.max(np.abs(x))


def amb_village(L: float, seed="village") -> np.ndarray:
    r = dsp.rng(seed)
    out = bed(L, lambda s: breeze(s, r, 0.08))
    n = len(out)

    def murmur(s):
        m = n_of(s)
        acc = np.zeros((m, 2))
        for i in range(12):
            v = babble_voice(r, s)
            acc += dsp.pan(dsp.lp(v, 2200), r.uniform(-0.8, 0.8)) * r.uniform(0.4, 1.0)
        return acc
    crowd = bed(L, murmur)
    out += crowd / (np.max(np.abs(crowd)) + 1e-9) * 0.16
    ev = np.zeros((n, 2))
    t = 2.0
    while t < L:  # carpenter far away
        p = r.uniform(-0.8, 0.8)
        for k in range(int(r.integers(3, 7))):
            place(ev, distant(gen_sfx.hammer(int(r.integers(0, 3))), 0.6), t + k * r.uniform(0.35, 0.5), p, 0.28)
        t += r.uniform(5.0, 11.0)
    t = 6.0
    while t < L:  # smith
        p = r.uniform(-0.6, 0.6)
        for k in range(int(r.integers(2, 5))):
            place(ev, distant(anvil(r), 0.7), t + k * 0.42, p, 0.12)
        t += r.uniform(12.0, 20.0)
    for t in (L * 0.35, L * 0.8):  # a door, a cart creak
        place(ev, distant(gen_sfx.door_close(0), 0.6), t, r.uniform(-0.7, 0.7), 0.06)
    return out + events_with_space(ev, n, 1.6, 0.35, "square")


# --------------------------------------------------------------------------- weather

def amb_rain(L: float, seed="rain") -> np.ndarray:
    r = dsp.rng(seed)

    def hiss(s):
        n = n_of(s)
        g = gusts(n, r, rate=0.1, lo=0.75, hi=1.0)
        ch = [dsp.lp(dsp.hp(dsp.pink(n, r), 450), 9000) * g * 0.3 for _ in range(2)]
        drops = np.zeros((n, 2))
        for _ in range(int(s * 900)):  # drops on leaves
            m = n_of(0.006)
            d = dsp.bp(r.standard_normal(m), r.uniform(1800, 7500), 2.5) * np.exp(-t_axis(m) / 0.0012)
            dsp.mix_at(drops, dsp.pan(d * r.uniform(0.05, 0.4), r.uniform(-1, 1)), int(r.uniform(0, n)))
        plinks = bubbles(s, r, 18, 1400, 3200, level=0.18)  # drops into puddles
        return np.stack(ch, -1) + drops + plinks
    out = bed(L, hiss)
    n = len(out)
    ev = np.zeros((n, 2))
    m = n_of(6.0)
    rumble = dsp.lp(dsp.brown(m, r), 140) * dsp.smooth_curve([(0, 0), (1.2, 1), (2.5, 0.7), (6.0, 0)], m)
    place(ev, rumble, L * 0.55, 0.3, 0.2)
    return out + wrap_tail(ev, n)


def amb_wind(L: float, seed="wind") -> np.ndarray:
    r = dsp.rng(seed)

    def howl(s):
        n = n_of(s)
        g = gusts(n, r, rate=0.12, lo=0.15, hi=1.0)
        ch = []
        for _ in range(2):
            src = dsp.pink(n, r)
            body = dsp.lp(dsp.hp(src, 120), 1200) * 0.5
            whist = np.zeros(n)
            for _ in range(3):
                centers = r.uniform(300, 520) * (1 + 0.5 * g) * (1 + 0.1 * dsp.slow_noise(n, 0.3, r, -1, 1))
                whist += dsp.swept_bp(r.standard_normal(n), centers, 14) * 0.5
            rust = dsp.hp(r.standard_normal(n), 3000) * 0.05 * g ** 2
            ch.append((body + whist * g) * g + rust + dsp.lp(dsp.brown(n, r), 90) * 0.07)
        return np.stack(ch, -1)
    return bed(L, howl)


AMBIENCE = {  # name -> (fn, loop seconds, target LUFS)
    "day": (amb_day, 75.0, -24.0),
    "river": (amb_river, 40.0, -25.0),
    "night": (amb_night, 75.0, -26.0),
    "village": (amb_village, 60.0, -27.0),
    "rain": (amb_rain, 40.0, -23.0),
    "wind": (amb_wind, 45.0, -25.0),
}


def build(names=None, out=OUT, verbose=True) -> dict:
    hashes = {}
    for name, (fn, L, target) in AMBIENCE.items():
        if names and name not in names:
            continue
        x = fn(L)
        x = x - x.mean(axis=0)
        x = x * dsp.undb(target - dsp.lufs(x))
        x = dsp.limit(x, -3.0)
        hashes[f"ambience/{name}.ogg"] = dsp.write_audio(os.path.join(out, f"{name}.ogg"), x, quality=3)
        if verbose:
            print(f"  ambience/{name}.ogg  {len(x) / SR:5.1f} s")
    return hashes


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--only", default="")
    ap.add_argument("--out", default=OUT)
    a = ap.parse_args()
    build([s for s in a.only.split(",") if s], a.out)
