"""Render the GENESIS sound effects (docs/specs/audio.md §7.1).

    python godot/tools/audio/gen_sfx.py [--only name,name] [--out DIR]

Every effect is synthesised from scratch (no samples): physical-ish models for
impacts and materials, additive bells and tines, filtered noise for air, water
and crowds. Mono, 44.1 kHz, peak-normalised per loudness tier (the `peak`
column below). Variants are written as <name>_<n>.ogg.
"""
from __future__ import annotations

import argparse
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import dsp  # noqa: E402
import instruments as ins  # noqa: E402
from dsp import SR, n_of, t_axis  # noqa: E402

OUT = os.path.normpath(os.path.join(os.path.dirname(__file__), "..", "..", "assets", "audio", "sfx"))


def _buf(sec: float) -> np.ndarray:
    return np.zeros(n_of(sec))


def _add(buf, x, t, g=1.0):
    dsp.mix_at(buf, x, n_of(t), g)


def _room(x: np.ndarray, wet: float, sec: float = 0.5, seed: str = "room") -> np.ndarray:
    """A touch of outdoor/room tail, folded back to mono."""
    ir = dsp.make_ir(sec, seed, damp_hz=5000, early=6)
    y = dsp.reverb(x, ir, wet)
    return y.mean(axis=1) * 1.41


def _trim(x: np.ndarray, floor_db: float = -70.0) -> np.ndarray:
    a = np.abs(x)
    keep = np.nonzero(a > dsp.undb(floor_db) * a.max())[0]
    end = int(keep[-1]) + n_of(0.01) if len(keep) else len(x)
    return dsp.fade(x[:end], 0.0, min(0.02, end / SR * 0.2))


def noise_burst(r, n, f, q, tau):
    t = t_axis(n)
    return dsp.bp(r.standard_normal(n), f, q) * np.exp(-t / tau)


def modal(freqs, amps, decays, sec, r=None, phase=True):
    """Sum of decaying sinusoids (struck object modes)."""
    n = n_of(sec)
    t = t_axis(n)
    out = np.zeros(n)
    for f, a, d in zip(freqs, amps, decays):
        ph = r.uniform(0, 6.28) if (r is not None and phase) else 0.0
        out += a * np.sin(2 * np.pi * f * t + ph) * np.exp(-t / d)
    return out * np.clip(t / 0.0008, 0, 1)


def thud(f0, f1, tau, sec=0.4):
    n = n_of(sec)
    t = t_axis(n)
    f = f1 + (f0 - f1) * np.exp(-t / 0.015)
    return np.sin(dsp.phase_of(f, n)) * np.exp(-t / tau) * np.clip(t / 0.001, 0, 1)


# --------------------------------------------------------------------------- UI

def ui_click(seed=0):
    r = dsp.rng(f"click{seed}")
    b = _buf(0.08)
    _add(b, noise_burst(r, n_of(0.01), 3200, 1.5, 0.0015), 0)
    _add(b, modal([1750, 3900], [1.0, 0.3], [0.012, 0.006], 0.06, r), 0, 0.8)
    return b


def ui_hover(seed=0):
    r = dsp.rng(f"hover{seed}")
    return modal([2650, 5300], [1.0, 0.2], [0.01, 0.004], 0.04, r)


def ui_open(seed=0):
    b = _buf(0.45)
    r = dsp.rng("open")
    n = n_of(0.18)
    sweep = dsp.swept_bp(r.standard_normal(n), np.linspace(600, 3500, n), 2.0) * np.sin(np.linspace(0, np.pi, n)) * 0.5
    _add(b, sweep, 0)
    _add(b, ins.harp(dsp.hz("D5"), 0.6, seed=1, ring=0.6)[:n_of(0.35)], 0.03)
    _add(b, ins.harp(dsp.hz("A5"), 0.6, seed=2, ring=0.6)[:n_of(0.35)], 0.09)
    return dsp.fade(b, 0, 0.1)


def ui_close(seed=0):
    b = _buf(0.4)
    r = dsp.rng("close")
    n = n_of(0.15)
    sweep = dsp.swept_bp(r.standard_normal(n), np.linspace(3000, 500, n), 2.0) * np.sin(np.linspace(0, np.pi, n)) * 0.45
    _add(b, sweep, 0)
    _add(b, ins.harp(dsp.hz("A5"), 0.55, seed=3, ring=0.5)[:n_of(0.3)], 0.0)
    _add(b, ins.harp(dsp.hz("D5"), 0.55, seed=4, ring=0.5)[:n_of(0.3)], 0.06)
    return dsp.fade(b, 0, 0.1)


def ui_confirm(seed=0):
    b = _buf(0.9)
    _add(b, ins.celesta(dsp.hz("D6"), 0.5, seed=1, t60=0.9), 0)
    _add(b, ins.celesta(dsp.hz("F#6"), 0.4, seed=2, t60=0.9), 0.0)
    _add(b, ins.celesta(dsp.hz("A6"), 0.6, seed=3, t60=1.0), 0.09)
    return b


def ui_error(seed=0):
    b = _buf(0.55)
    for i, (n, t) in enumerate((("E4", 0.0), ("C4", 0.11))):
        f = dsp.hz(n)
        x = modal([f, f * 3.9, f * 9.2], [1.0, 0.25, 0.05], [0.12, 0.04, 0.01], 0.4, dsp.rng(f"err{i}"))
        _add(b, x, t)
    return dsp.lp(b, 3000)


def notification(seed=0):
    b = _buf(1.4)
    # a soft wooden two-note call (was celesta A5/E6: too bright)
    _add(b, ins.harp(dsp.hz("A4"), 0.5, seed=5, ring=1.2, damp=0.9), 0)
    _add(b, ins.harp(dsp.hz("D5"), 0.45, seed=6, ring=1.2, damp=0.9), 0.13)
    return dsp.lp(b, 3000)


def error_buzz(seed=0):
    b = _buf(0.5)
    n = n_of(0.16)
    t = t_axis(n)
    for k in range(2):
        tone = np.sign(np.sin(2 * np.pi * 146 * t)) * 0.5 + np.sign(np.sin(2 * np.pi * 155 * t)) * 0.5
        tone = dsp.lp(tone, 1400) * dsp.env_adsr(n, 0.005, 0.05, 0.8, 0.03)
        _add(b, tone, k * 0.2)
    return b


# --------------------------------------------------------------------------- building

def place_blueprint(seed=0):
    r = dsp.rng("place")
    b = _buf(1.0)
    _add(b, thud(170, 85, 0.07), 0)
    _add(b, noise_burst(r, n_of(0.05), 700, 1.0, 0.008), 0, 0.4)
    for i, n in enumerate(("D5", "A5")):
        _add(b, ins.celesta(dsp.hz(n), 0.25, seed=i, t60=0.8), 0.03 + i * 0.05)
    return _room(b, 0.15)


def cancel(seed=0):
    r = dsp.rng("cancel")
    b = _buf(0.5)
    n = n_of(0.25)
    sw = dsp.swept_bp(r.standard_normal(n), np.geomspace(2500, 400, n), 1.5) * np.sin(np.linspace(0, np.pi, n)) ** 2
    _add(b, sw, 0, 0.6)
    _add(b, thud(220, 140, 0.04, 0.2), 0.12, 0.6)
    return b


def hammer(seed=0):
    """A wooden mallet on a timber beam: a warm knock (modes 150-700 Hz), a soft
    felt-like transient and no metallic ring (the owner's playtest heard the old
    nail ping at 2.6-6.9 kHz as a shrill, endless "blink")."""
    r = dsp.rng(f"knock{seed}")
    b = _buf(0.45)
    f = r.uniform(0.88, 1.12)
    _add(b, thud(190 * f, 120 * f, 0.035, 0.3), 0, 0.9)
    body = modal(f * np.array([310, 540, 760]), [1.0, 0.45, 0.2], [0.045, 0.03, 0.018], 0.35, r)
    _add(b, body, 0, 0.8)
    _add(b, dsp.lp(noise_burst(r, n_of(0.02), 900, 0.7, 0.003), 1800), 0, 0.5)
    return dsp.lp(_room(_trim(b), 0.1, seed="hroom"), 2200)


def saw_stroke(r, sec, forward=True):
    n = n_of(sec)
    t = t_axis(n)
    teeth = np.abs(np.sin(np.pi * t * (r.uniform(38, 46))))  # tooth rate rasp
    rasp = dsp.bp(r.standard_normal(n), 1500 if forward else 1250, 1.0) * (0.4 + teeth ** 6)
    rasp += dsp.bp(r.standard_normal(n), 650, 1.6) * 0.5
    rasp = dsp.lp(rasp, 3000)
    env = np.sin(np.pi * t / sec) ** 0.8
    return rasp * env


def saw(seed=0):
    r = dsp.rng(f"saw{seed}")
    b = _buf(1.4)
    _add(b, saw_stroke(r, 0.55, True), 0)
    _add(b, saw_stroke(r, 0.5, False), 0.6, 0.8)
    return _room(b, 0.1)


def construction_loop(seed=0):
    """8 s seamless loop: hammering pairs, saw strokes, the odd plank."""
    r = dsp.rng("construction")
    L = 8.0
    b = _buf(L)
    t = 0.2
    while t < L:
        for k in range(int(r.integers(2, 4))):
            h = hammer(int(r.integers(0, 4)))
            dsp.mix_wrap(b, h, n_of(t + k * r.uniform(0.45, 0.6)), r.uniform(0.5, 0.9))
        t += r.uniform(2.4, 3.6)
    t = 1.0
    while t < L:
        for k in range(int(r.integers(2, 4))):
            dsp.mix_wrap(b, saw_stroke(r, 0.5, k % 2 == 0), n_of(t + k * 0.55), 0.35)
        t += r.uniform(3.5, 4.5)
    for t in (3.1, 6.6):
        plank = modal(r.uniform(0.9, 1.1) * np.array([180, 410, 760]), [1, 0.6, 0.3], [0.09, 0.05, 0.03], 0.4, r)
        dsp.mix_wrap(b, plank + noise_burst(r, n_of(0.4), 1200, 0.8, 0.01) * 0.3, n_of(t), 0.5)
    return b


def construction_finish(seed=0):
    b = _buf(2.4)
    for i, m in enumerate((62, 66, 69, 74, 78)):
        _add(b, ins.harp(dsp.midi_hz(m), 0.45, seed=i), i * 0.06)
    _add(b, ins.bell(dsp.hz("D5"), 0.25, seed=2, length=2.0, t60_scale=0.25), 0.3)
    return _room(b, 0.2, 0.9)


def demolish(seed=0):
    r = dsp.rng("demolish")
    b = _buf(2.0)
    _add(b, door_creak(r, 0.5, 1.0), 0, 0.4)
    for k in range(9):
        t = 0.45 + k * r.uniform(0.04, 0.12)
        plank = modal(r.uniform(0.6, 1.4) * np.array([160, 390, 720, 1300]), [1, 0.6, 0.3, 0.2],
                      [0.12, 0.07, 0.04, 0.02], 0.6, r)
        _add(b, plank, t, r.uniform(0.4, 1.0))
    _add(b, dsp.lp(r.standard_normal(n_of(1.2)), 800) * np.exp(-t_axis(n_of(1.2)) / 0.35) * 0.5, 0.45)
    _add(b, thud(120, 55, 0.18, 0.8), 0.45, 0.8)
    return _room(b, 0.2, 0.8)


# --------------------------------------------------------------------------- work

def axe_chop(seed=0):
    r = dsp.rng(f"axe{seed}")
    b = _buf(0.6)
    f = r.uniform(0.9, 1.12)
    _add(b, thud(260 * f, 120 * f, 0.06, 0.4), 0)
    _add(b, modal(f * np.array([520, 980, 1650]), [0.6, 0.4, 0.25], [0.06, 0.04, 0.025], 0.4, r), 0, 0.8)
    _add(b, noise_burst(r, n_of(0.08), 1700, 0.7, 0.012), 0, 1.6)
    # a few chips
    for _ in range(3):
        _add(b, noise_burst(r, n_of(0.02), r.uniform(2500, 5000), 3, 0.003), r.uniform(0.03, 0.15), 0.2)
    return _room(_trim(b), 0.18, seed="forest")


def pickaxe(seed=0):
    r = dsp.rng(f"pick{seed}")
    b = _buf(0.7)
    f = r.uniform(0.92, 1.08)
    _add(b, dsp.lp(noise_burst(r, n_of(0.02), 1800, 0.8, 0.0015), 3000), 0, 0.6)
    _add(b, modal(f * np.array([820, 1310, 1960]), [0.6, 0.35, 0.15], [0.03, 0.02, 0.012], 0.3, r), 0, 0.6)
    _add(b, thud(200, 110, 0.035, 0.2), 0, 0.8)
    for _ in range(int(r.integers(6, 12))):  # crumble
        _add(b, noise_burst(r, n_of(0.015), r.uniform(900, 2400), 2, 0.002), r.uniform(0.03, 0.3), r.uniform(0.05, 0.15))
    return dsp.lp(_room(_trim(b), 0.15, seed="quarry"), 3500)


def hoe(seed=0):
    r = dsp.rng(f"hoe{seed}")
    b = _buf(0.6)
    _add(b, thud(150, 70, 0.04, 0.3), 0, 0.8)
    n = n_of(0.25)
    scrape = dsp.lp(r.standard_normal(n), 1800) * np.sin(np.pi * np.linspace(0, 1, n)) ** 2
    _add(b, scrape, 0.04, 0.5)
    for _ in range(8):
        _add(b, noise_burst(r, n_of(0.012), r.uniform(800, 2500), 2, 0.003), r.uniform(0.02, 0.3), 0.15)
    return _trim(b)


def footstep_grass(seed=0):
    r = dsp.rng(f"grass{seed}")
    b = _buf(0.25)
    n = n_of(0.16)
    sw = dsp.bp(r.standard_normal(n), r.uniform(2500, 4000), 0.8) * np.sin(np.pi * np.linspace(0, 1, n)) ** 1.5
    _add(b, sw, 0.01, 0.6)
    _add(b, thud(90, 60, 0.03, 0.12), 0, 0.5)
    return dsp.fade(b, 0, 0.04)


def footstep_path(seed=0):
    r = dsp.rng(f"path{seed}")
    b = _buf(0.25)
    _add(b, thud(110, 70, 0.025, 0.12), 0, 0.25)
    for _ in range(int(r.integers(18, 28))):
        _add(b, noise_burst(r, n_of(0.008), r.uniform(1500, 5000), 2.0, 0.0012), r.uniform(0.0, 0.11) ** 1.4 * 3,
             r.uniform(0.4, 1.0))
    return dsp.fade(b, 0, 0.04)


def door_creak(r, sec, pitch=1.0):
    """Stick-slip friction pulses through wooden resonances."""
    n = n_of(sec)
    t = t_axis(n)
    rate = pitch * (45 + 50 * dsp.slow_noise(n, 3.0, r) + 20 * np.sin(np.pi * t / sec))
    ph = np.cumsum(rate) / SR
    pulses = (np.diff(np.floor(ph), prepend=0) > 0).astype(float) * r.uniform(0.6, 1.0, n)
    body = dsp.bp(pulses, 650, 6) + dsp.bp(pulses, 1300, 8) * 0.7 + dsp.bp(pulses, 2400, 10) * 0.4
    return body * np.sin(np.pi * t / sec) ** 0.5


def door_open(seed=0):
    r = dsp.rng("door_open")
    b = _buf(1.2)
    _add(b, modal([1900, 3300], [0.5, 0.3], [0.02, 0.01], 0.1, r), 0)  # latch
    _add(b, door_creak(r, 0.8), 0.08, 0.6)
    return _room(b, 0.2, 0.4, "house")


def door_close(seed=0):
    r = dsp.rng("door_close")
    b = _buf(0.6)
    _add(b, thud(130, 75, 0.06, 0.4), 0)
    _add(b, modal([240, 520, 910], [0.6, 0.4, 0.2], [0.06, 0.04, 0.02], 0.3, r), 0, 0.6)
    _add(b, modal([2100, 3500], [0.4, 0.25], [0.02, 0.01], 0.1, r), 0.03, 0.6)
    return _room(b, 0.2, 0.4, "house")


def coin(r):
    f = r.uniform(0.9, 1.15)
    return modal(f * np.array([3150, 4870, 6610, 8250]), [0.6, 0.45, 0.3, 0.2],
                 r.uniform(0.6, 1.2) * np.array([0.25, 0.15, 0.09, 0.05]), 0.5, r)


def coins(seed=0):
    r = dsp.rng(f"coins{seed}")
    b = _buf(0.9)
    times = np.sort(r.uniform(0, 0.35, 6))
    for k, t in enumerate(times):
        _add(b, coin(r), t, 1.0 - 0.1 * k)
    return _room(b, 0.1)


def harvest(seed=0):
    r = dsp.rng(f"harvest{seed}")
    b = _buf(1.1)
    for k in range(2):
        n = n_of(0.22)
        sw = dsp.bp(r.standard_normal(n), 3200, 0.7) * np.sin(np.pi * np.linspace(0, 1, n)) ** 2
        _add(b, sw, k * 0.18, 0.5)
    _add(b, ins.celesta(dsp.hz("D5"), 0.35, seed=1, t60=0.8), 0.35)
    _add(b, ins.celesta(dsp.hz("A5"), 0.3, seed=2, t60=0.8), 0.43)
    return b


def tree_fall(seed=0):
    r = dsp.rng("treefall")
    b = _buf(3.2)
    _add(b, door_creak(r, 1.3, 0.6), 0, 0.6)
    n = n_of(0.9)
    sw = dsp.swept_bp(r.standard_normal(n), np.geomspace(1500, 400, n), 1.0) * np.sin(np.pi * np.linspace(0, 1, n))
    _add(b, sw, 1.0, 0.5)
    _add(b, thud(120, 60, 0.25, 1.2), 1.8, 0.8)
    _add(b, dsp.lp(r.standard_normal(n_of(1.0)), 600) * np.exp(-t_axis(n_of(1.0)) / 0.25), 1.8, 0.6)
    for _ in range(12):  # branches snapping on impact
        _add(b, noise_burst(r, n_of(0.03), r.uniform(1500, 4000), 1.5, 0.005), 1.8 + r.uniform(0, 0.4), 0.3)
    return _room(b, 0.25, 1.0, "forest")


# --------------------------------------------------------------------------- faith

def bell_chapel(seed=0):
    return ins.bell(dsp.hz("A4"), 0.9, seed=11, length=6.0)


def shrine_chime(seed=0):
    b = _buf(3.0)
    for i, (n, t) in enumerate((("A4", 0), ("D5", 0.2), ("E5", 0.38), ("F#5", 0.6))):
        _add(b, ins.celesta(dsp.hz(n), 0.45, seed=i, t60=1.8), t)
    ch = ins.choir([dsp.hz("D4"), dsp.hz("A4")], 1.4, 0.35, seed=1, vowel="o", attack=0.4).mean(axis=1)
    _add(b, ch, 0.0)
    return _room(b, 0.3, 1.5, "shrine")


def sparkle(r, n_notes, span, start_m=86, vel=0.35, pent=(0, 2, 4, 7, 9)):
    b = _buf(span + 1.2)
    for k in range(n_notes):
        oct_, deg = divmod(k, len(pent))
        m = start_m + 12 * oct_ + pent[deg] - 12
        _add(b, ins.celesta(dsp.midi_hz(m), vel * r.uniform(0.8, 1.0), seed=k, t60=0.9), k * span / n_notes)
    return dsp.lp(b, 4000)


def faith_gain(seed=0):
    return sparkle(dsp.rng("faith"), 5, 0.4, 86, 0.4)


def whoosh(r, sec, f0, f1, q=1.2):
    n = n_of(sec)
    env = np.sin(np.pi * np.linspace(0, 1, n)) ** 2
    return dsp.swept_bp(r.standard_normal(n), np.geomspace(f0, f1, n), q) * env


def miracle_bless(seed=0):
    r = dsp.rng("bless")
    b = _buf(3.5)
    _add(b, whoosh(r, 1.0, 400, 3000), 0, 0.4)
    ch = ins.choir([dsp.hz(n) for n in ("D4", "F#4", "A4")], 1.6, 0.6, seed=2, vowel="a", attack=0.5).mean(axis=1)
    _add(b, ch, 0.2)
    for i, m in enumerate((62, 66, 69, 74, 78, 81, 86)):
        _add(b, ins.harp(dsp.midi_hz(m), 0.3, seed=i), 0.15 + i * 0.05)
    _add(b, sparkle(r, 7, 0.6, 90, 0.25), 0.7)
    return _room(b, 0.3, 2.0, "heaven")


def miracle_heal(seed=0):
    r = dsp.rng("heal")
    b = _buf(3.2)
    pad = ins.pad([dsp.hz(n) for n in ("G3", "D4", "B4")], 1.6, 0.5, attack=0.6, release=1.0).mean(axis=1)
    _add(b, pad, 0)
    for i, n in enumerate(("B5", "D6", "G6", "B6")):
        _add(b, ins.celesta(dsp.hz(n), 0.35, seed=i, t60=1.6), 0.35 + i * 0.16)
    _add(b, whoosh(r, 1.4, 300, 1800, 0.8), 0.1, 0.25)
    return _room(b, 0.3, 1.8, "heaven")


def miracle_rain(seed=0):
    r = dsp.rng("mrain")
    b = _buf(4.0)
    _add(b, whoosh(r, 1.2, 2000, 300, 0.9), 0, 0.5)
    n = n_of(2.6)
    rumble = dsp.lp(dsp.brown(n, r), 220) * np.sin(np.pi * np.linspace(0, 1, n)) ** 1.5
    _add(b, rumble, 0.3, 0.35)
    for _ in range(260):
        t = 0.8 + r.uniform(0, 3.0) ** 1.0
        _add(b, noise_burst(r, n_of(0.01), r.uniform(1800, 6500), 3, 0.0015), t, r.uniform(0.05, 0.25))
    return dsp.fade(_room(b, 0.3, 1.2, "sky"), 0, 0.8)


def miracle_hasten(seed=0):
    r = dsp.rng("hasten")
    b = _buf(2.0)
    _add(b, whoosh(r, 0.7, 300, 5000, 1.5), 0, 0.7)
    for k in range(10):  # ticking speeds up
        t = 0.05 + 0.9 * (1 - (1 - k / 10) ** 1.6)
        _add(b, modal([3000, 5200], [0.4, 0.2], [0.01, 0.005], 0.05, r), t, 0.4)
    for i, m in enumerate((74, 76, 78, 81, 83, 86)):
        _add(b, ins.harp(dsp.midi_hz(m), 0.3, seed=i, ring=1.0), 0.4 + i * 0.035)
    return _room(b, 0.2, 1.0, "heaven")


# --------------------------------------------------------------------------- events

def settler_horn(seed=0):
    b = _buf(4.0)
    _add(b, ins.horn(dsp.hz("D4"), 0.7, 0.8, attack=0.08), 0)
    _add(b, ins.horn(dsp.hz("A4"), 0.4, 0.75), 0.75)
    _add(b, ins.horn(dsp.hz("D5"), 1.4, 0.8, attack=0.1), 1.15)
    return _room(b, 0.45, 2.2, "valley")


def birth(seed=0):
    b = _buf(3.0)
    for i, (n, t) in enumerate((("F#5", 0), ("A5", 0.3), ("D6", 0.6), ("C#6", 0.9), ("D6", 1.35))):
        _add(b, ins.celesta(dsp.hz(n), 0.45, seed=i, t60=1.8), t)
    _add(b, ins.pad([dsp.hz("D4"), dsp.hz("A4")], 1.6, 0.25, attack=0.4, release=0.8).mean(axis=1), 0)
    return _room(b, 0.25, 1.2, "house")


def wedding_bells(seed=0):
    b = _buf(6.5)
    changes = [("D5", "B4", "A4", "F#4"), ("D5", "A4", "B4", "F#4"), ("B4", "D5", "F#4", "A4")]
    t = 0.0
    for row in changes:
        for i, n in enumerate(row):
            _add(b, ins.bell(dsp.hz(n), 0.45, seed=i, length=3.0, t60_scale=0.5), t)
            t += 0.34
    return _room(b, 0.3, 2.0, "chapel")


def funeral_toll(seed=0):
    b = _buf(8.0)
    for k in range(2):
        _add(b, ins.bell(dsp.hz("B3"), 0.8, seed=31, length=5.5, t60_scale=0.9), k * 2.8)
    return _room(b, 0.3, 2.5, "chapel")


def feud_sting(seed=0):
    r = dsp.rng("feud")
    b = _buf(2.4)
    n = n_of(1.6)
    t = t_axis(n)
    trem = 0.6 + 0.4 * np.sin(2 * np.pi * 9 * t) ** 2
    low = ins.cello(dsp.hz("B2"), 1.5, 0.6) [:n] * trem + ins.cello(dsp.hz("C3"), 1.5, 0.5)[:n] * trem
    _add(b, low, 0)
    _add(b, thud(90, 50, 0.2, 0.6), 0, 0.8)
    _add(b, ins.flute(dsp.hz("F5"), 0.9, 0.25, vib=0.008), 0.35)
    _add(b, ins.flute(dsp.hz("E5"), 0.6, 0.2, vib=0.008), 1.2)
    _add(b, noise_burst(r, n_of(0.3), 300, 0.7, 0.08), 0, 0.2)
    return _room(b, 0.25, 1.2, "feud")


def festival_cheer(seed=0):
    r = dsp.rng("cheer")
    b = _buf(3.6)
    crowd_env = dsp.smooth_curve([(0, 0.0), (0.25, 1.0), (1.4, 0.9), (3.2, 0.0)], len(b))
    # applause
    for _ in range(22):
        t = r.uniform(0.05, 0.3)
        rate = r.uniform(3.5, 6.0)
        while t < 3.2:
            clap = noise_burst(r, n_of(0.03), r.uniform(900, 2600), 1.2, r.uniform(0.006, 0.012))
            _add(b, clap, t, r.uniform(0.25, 0.5) * crowd_env[min(len(b) - 1, n_of(t))])
            t += 1.0 / rate * r.uniform(0.85, 1.15)
    # voices: "hey!" / "yaaay" glides through vowel formants
    for k in range(9):
        dur = r.uniform(0.35, 0.8)
        n = n_of(dur)
        tt = t_axis(n)
        f0 = r.uniform(170, 320)
        f = f0 * (1 + 0.25 * np.clip(tt / 0.12, 0, 1)) * (1 - 0.15 * np.clip((tt - dur * 0.5) / dur, 0, 1))
        base = dsp.phase_of(f, n)
        src = sum(np.sin(h * base) / h ** 0.9 for h in range(1, 25))
        voice = dsp.bp(src, 700, 5) + dsp.bp(src, 1700, 8) * 0.6 + dsp.bp(src, 2600, 10) * 0.3
        voice *= dsp.env_adsr(n, 0.03, 0.2, 0.7, 0.15)
        _add(b, voice / (np.max(np.abs(voice)) + 1e-9), r.uniform(0.05, 0.9), r.uniform(0.15, 0.3))
    # a whistle
    n = n_of(0.5)
    tt = t_axis(n)
    wh = np.sin(dsp.phase_of(2200 + 900 * np.clip(tt / 0.15, 0, 1) - 300 * np.clip((tt - 0.3) / 0.2, 0, 1), n))
    _add(b, wh * dsp.env_adsr(n, 0.02, 0.1, 0.8, 0.1) * 0.2, 0.5)
    return _room(b, 0.3, 1.0, "square")


def tier_up(seed=0):
    b = _buf(3.5)
    spb = 0.3
    t = 0.0
    for (a, d), (c, _) in zip((("A4", 1), ("D5", 1), ("F#5", 1), ("A5", 4)), (("F#4", 1), ("A4", 1), ("D5", 1), ("F#5", 4))):
        _add(b, ins.horn(dsp.hz(a), d * spb * 0.95, 0.6), t)
        _add(b, ins.horn(dsp.hz(c), d * spb * 0.95, 0.42, seed=3), t + 0.01)
        t += d * spb
    _add(b, ins.frame_drum(0.7, seed=5, pitch=80, muffle=1.5), 0.9)
    _add(b, sparkle(dsp.rng("tier"), 5, 0.3, 86, 0.25), 0.95)
    return _room(b, 0.3, 1.6, "valley")


# --------------------------------------------------------------------------- table

# name -> (render fn, peak dBFS, variants)  (peaks: docs/specs/audio.md §3.2)
SFX = {
    "ui_click": (ui_click, -14, 1), "ui_hover": (ui_hover, -22, 1), "ui_open": (ui_open, -13, 1),
    "ui_close": (ui_close, -14, 1), "ui_confirm": (ui_confirm, -11, 1), "ui_error": (ui_error, -12, 1),
    "notification": (notification, -16, 1), "error_buzz": (error_buzz, -13, 1),
    "place_blueprint": (place_blueprint, -12, 1), "cancel": (cancel, -10, 1),
    "construction_loop": (construction_loop, -17, 1), "construction_finish": (construction_finish, -10, 1),
    "hammer": (hammer, -16, 4), "saw": (saw, -17, 2), "demolish": (demolish, -6, 1),
    "axe_chop": (axe_chop, -13, 3), "pickaxe": (pickaxe, -16, 3), "hoe": (hoe, -17, 3),
    "footstep_grass": (footstep_grass, -16, 4), "footstep_path": (footstep_path, -15, 4),
    "door_open": (door_open, -10, 1), "door_close": (door_close, -9, 1),
    "coins": (coins, -8, 2), "harvest": (harvest, -14, 2), "tree_fall": (tree_fall, -5, 1),
    "bell_chapel": (bell_chapel, -4, 1), "shrine_chime": (shrine_chime, -14, 1), "faith_gain": (faith_gain, -15, 1),
    "miracle_bless": (miracle_bless, -5, 1), "miracle_heal": (miracle_heal, -6, 1),
    "miracle_rain": (miracle_rain, -5, 1), "miracle_hasten": (miracle_hasten, -6, 1),
    "settler_horn": (settler_horn, -9, 1), "birth": (birth, -8, 1), "wedding_bells": (wedding_bells, -6, 1),
    "funeral_toll": (funeral_toll, -5, 1), "feud_sting": (feud_sting, -8, 1),
    "festival_cheer": (festival_cheer, -5, 1), "tier_up": (tier_up, -6, 1),
}


def build(names=None, out=OUT, verbose=True) -> dict:
    hashes = {}
    for name, (fn, peak, var) in SFX.items():
        if names and name not in names:
            continue
        for v in range(var):
            x = fn(v)
            x = dsp.hp(x, 30.0)
            if name != "construction_loop":
                x = _trim(x)
            x = dsp.normalize_peak(x, peak)
            fname = f"{name}_{v + 1}.ogg" if var > 1 else f"{name}.ogg"
            hashes[f"sfx/{fname}"] = dsp.write_audio(os.path.join(out, fname), x, quality=4)
            if verbose:
                print(f"  sfx/{fname:28} {len(x) / SR:5.2f} s")
    return hashes


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--only", default="")
    ap.add_argument("--out", default=OUT)
    a = ap.parse_args()
    build([s for s in a.only.split(",") if s], a.out)
