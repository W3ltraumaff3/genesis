"""Compose and render the GENESIS music (docs/specs/audio.md §7.3).

Five original pastoral tracks plus short stingers, all in D major and its
neighbours (G major, B minor, D lydian), played by synthesised harp, lute,
wooden flute, celesta, pads, upright bass / cello and light folk percussion.

    python godot/tools/audio/gen_music.py [--only menu,morning] [--out DIR]

The melodies and chord charts below are hand-written; accompaniment patterns
(arpeggios, bass, percussion) are generated from the charts. Humanisation uses
seeded generators, so every render is identical.
"""
from __future__ import annotations

import argparse
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import dsp  # noqa: E402
import instruments as ins  # noqa: E402
from dsp import SR  # noqa: E402

OUT = os.path.normpath(os.path.join(os.path.dirname(__file__), "..", "..", "assets", "audio", "music"))

# --------------------------------------------------------------------------- harmony

QUALITIES = {
    "": [0, 4, 7], "m": [0, 3, 7], "7": [0, 4, 7, 10], "m7": [0, 3, 7, 10], "maj7": [0, 4, 7, 11],
    "sus4": [0, 5, 7], "sus2": [0, 2, 7], "add9": [0, 4, 7, 14], "madd9": [0, 3, 7, 14], "6": [0, 4, 7, 9],
}
PC = {"C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11}


def pitch_class(name: str) -> int:
    pc = PC[name[0]]
    for ch in name[1:]:
        pc += 1 if ch == "#" else -1 if ch == "b" else 0
    return pc % 12


class Chord:
    def __init__(self, sym: str):
        self.sym = sym
        main, _, slash = sym.partition("/")
        root_len = 2 if len(main) > 1 and main[1] in "#b" else 1
        self.root = pitch_class(main[:root_len])
        self.ivals = QUALITIES[main[root_len:]]
        self.bass = pitch_class(slash) if slash else self.root

    def arp_notes(self) -> list[int]:
        """Six arpeggio pitches (midi) from a root between C3 and B3."""
        r = 48 + self.root
        third = [i for i in self.ivals if i in (2, 3, 4, 5)][0]
        fifth = 7
        top = 14 if 14 in self.ivals else (10 if 10 in self.ivals else (11 if 11 in self.ivals else 12))
        return [r, r + fifth, r + 12, r + 12 + third, r + 12 + fifth, r + 12 + top]

    def pad_notes(self, center: int = 60) -> list[int]:
        """Close voicing of the chord tones around `center` (no doubled bass)."""
        notes = []
        for iv in self.ivals:
            pc = (self.root + iv) % 12
            m = center - 6 + ((pc - (center - 6)) % 12)
            notes.append(m)
        return sorted(set(notes))

    def bass_note(self) -> int:
        return 36 + ((self.bass - 36) % 12) if self.bass >= 0 else 36  # C2..B2


def parse_bars(chart: str) -> list[list[Chord]]:
    return [[Chord(s) for s in bar.split()] for bar in chart.split("|")]


def parse_melody(text: str) -> list[tuple[int | None, float]]:
    out = []
    for tok in text.replace("|", " ").split():
        n, _, d = tok.partition(":")
        out.append((None if n == "-" else dsp.midi(n), float(d)))
    return out


# --------------------------------------------------------------------------- patterns

ARP = {  # name -> (steps per beat, indices per bar; None = rest)
    "flow4": (2, [0, 1, 2, 3, 4, 3, 2, 1]),
    "rise4": (2, [0, 1, 2, 3, 4, 5, 4, 2]),
    "slow4": (2, [0, None, 2, 3, 4, None, 3, None]),
    "waltz3": (2, [0, 1, 2, 3, 4, 3]),
    "night3": (2, [0, None, 2, None, 4, 3]),
    "sparse3": (1, [0, None, 5]),
    "jig6": (1, [0, 3, 4, 1, 3, 4]),
}
BASS = {  # name -> list of (beat, length beats, which: root/fifth)
    "half4": [(0, 2, "r"), (2, 2, "f")],
    "whole4": [(0, 4, "r")],
    "whole3": [(0, 3, "r")],
    "jig6": [(0, 3, "r"), (3, 3, "f")],
}
PERC = {  # name -> list of (beat, instrument, velocity)
    "shaker4": [(b / 2, "shaker", 0.55 if b % 2 else 0.3) for b in range(8)],
    "light4": [(0, "drum", 0.5), (2, "drum", 0.3)] + [(b + 0.5, "shaker", 0.45) for b in range(4)],
    "jig6": [(0, "drum", 0.7), (3, "drum", 0.45), (5, "drum", 0.2)] + [(b, "shaker", 0.5 if b % 3 else 0.25) for b in range(6)],
    "jig6tamb": [(0, "drum", 0.7), (3, "drum", 0.45), (5, "drum", 0.2), (3, "tamb", 0.35)]
    + [(b, "shaker", 0.5 if b % 3 else 0.25) for b in range(6)],
}

SCALES = {"D": [2, 4, 6, 7, 9, 11, 1], "G": [7, 9, 11, 0, 2, 4, 6], "Bm": [11, 1, 2, 4, 6, 7, 9],
          "Dlyd": [2, 4, 6, 8, 9, 11, 1]}


def harmonize(mel, scale_pcs, steps=-2, min_beats=1.0):
    """Diatonic parallel line (default a third below) on notes of at least
    min_beats; shorter notes become rests so the counter line stays calm."""
    out = []
    pcs = sorted(scale_pcs)
    for m, d in mel:
        if m is None or d < min_beats:
            out.append((None, d))
            continue
        # degree of the note in the scale (nearest if chromatic)
        oct_, pc = divmod(m, 12)
        idx = min(range(len(pcs)), key=lambda i: min((pcs[i] - pc) % 12, (pc - pcs[i]) % 12))
        k = idx + steps
        o = oct_ + k // len(pcs)
        out.append((o * 12 + pcs[k % len(pcs)], d))
    return out


# --------------------------------------------------------------------------- arranger

class Song:
    def __init__(self, name: str, bpm: float, beats: int, key: str, seed: int, reverb_s: float = 2.6):
        self.name = name
        self.spb = 60.0 / bpm  # seconds per beat
        self.beats = beats
        self.key = key
        self.seed = seed
        self.rng = dsp.rng(f"song:{name}:{seed}")
        self.sections: list[dict] = []
        self.reverb_s = reverb_s

    def section(self, chart: str, **kw) -> None:
        kw["bars"] = parse_bars(chart)
        self.sections.append(kw)

    def length_s(self) -> float:
        return sum(len(s["bars"]) for s in self.sections) * self.beats * self.spb

    # ---- rendering
    def render(self) -> np.ndarray:
        total = self.length_s() + 7.0
        n = dsp.n_of(total)
        stems = {k: np.zeros((n, 2)) for k in ("lead", "counter", "arp", "pad", "bass", "perc")}
        bar_t = self.beats * self.spb
        t0 = 1.2  # a little lead-in silence before the first note
        prev_end_chord = None
        for si, sec in enumerate(self.sections):
            bars = sec["bars"]
            dyn = sec.get("dyn", 1.0)
            for bi, chords in enumerate(bars):
                bstart = t0 + bi * bar_t
                per = bar_t / len(chords)
                for ci, ch in enumerate(chords):
                    cs = bstart + ci * per
                    if sec.get("pad", 0):
                        self._pad(stems["pad"], ch, cs, per, sec["pad"] * dyn, sec.get("pad_center", 60))
                    if sec.get("bass"):
                        self._bass(stems["bass"], ch, cs, ci, len(chords), sec["bass"], sec.get("bass_inst", "bass"), dyn)
                if sec.get("arp"):
                    self._arp(stems["arp"], chords, bstart, sec["arp"], sec.get("arp_inst", "harp"), sec.get("arp_vel", 0.5) * dyn)
                if sec.get("perc"):
                    self._perc(stems["perc"], bstart, sec["perc"], sec.get("perc_vel", 1.0) * dyn)
                prev_end_chord = chords[-1]
            if sec.get("melody"):
                mel = parse_melody(sec["melody"])
                want = len(bars) * self.beats
                got = sum(d for _, d in mel)
                assert abs(got - want) < 1e-6, f"{self.name} section {si}: melody {got} beats, chart {want}"
                inst = sec.get("lead", "flute")
                self._line(stems["lead"], mel, t0, inst, sec.get("lead_vel", 0.55) * dyn, sec.get("lead_oct", 0),
                           sec.get("lead_pan", 0.08))
                if sec.get("counter"):
                    cmel = harmonize(mel, SCALES[sec.get("scale", self.key)], sec.get("counter_steps", -2),
                                     sec.get("counter_min", 1.0))
                    self._line(stems["counter"], cmel, t0, sec["counter"], sec.get("counter_vel", 0.35) * dyn,
                               sec.get("counter_oct", 0), -0.3)
            t0 += len(bars) * bar_t
        # final ring: let the last chord bloom on the harp
        if prev_end_chord is not None and self.sections[-1].get("final_roll", True):
            for k, m in enumerate(prev_end_chord.arp_notes()):
                note = ins.harp(dsp.midi_hz(m), 0.38, seed=k + 900)
                dsp.mix_at(stems["arp"], dsp.pan(note, -0.2 + 0.08 * k), dsp.n_of(t0 + k * 0.07))
        return self._mix(stems)

    def _jit(self, ms: float = 7.0) -> float:
        return float(self.rng.uniform(-ms, ms)) / 1000.0

    def _pad(self, buf, ch: Chord, start, dur, vel, center):
        freqs = [dsp.midi_hz(m) for m in ch.pad_notes(center)]
        p = ins.pad(freqs, dur + 0.35, vel, seed=int(start * 10), attack=min(0.7, dur * 0.3), release=1.6)
        dsp.mix_at(buf, p, dsp.n_of(start - 0.15))

    def _bass(self, buf, ch: Chord, start, ci, nchords, pattern, inst, dyn):
        span = self.beats / nchords
        for beat, length, which in BASS[pattern]:
            if beat >= span and nchords > 1:
                continue
            m = ch.bass_note() + (7 if which == "f" else 0)
            if m > 47:
                m -= 12
            dur = min(length, span - beat) * self.spb
            t = start + beat * self.spb + self._jit(5)
            if inst == "cello":
                note = ins.cello(dsp.midi_hz(m), dur * 0.97, 0.5 * dyn, seed=int(t * 100))
            else:
                note = ins.bass(dsp.midi_hz(m), dur * 0.9, (0.6 if which == "r" else 0.48) * dyn, seed=int(t * 100))
            dsp.mix_at(buf, dsp.pan(note, 0.0), dsp.n_of(t))

    def _arp(self, buf, chords, bstart, pattern, inst, vel):
        per_beat, idxs = ARP[pattern]
        step = self.spb / per_beat
        steps = len(idxs)
        for i, ix in enumerate(idxs):
            if ix is None:
                continue
            beat_pos = i / per_beat
            ci = min(int(beat_pos / (self.beats / len(chords))), len(chords) - 1)
            ch = chords[ci]
            chord_end = bstart + (ci + 1) * self.beats / len(chords) * self.spb
            m = ch.arp_notes()[ix]
            t = bstart + i * step + self._jit(8)
            accent = 1.0 if i == 0 else (0.85 if (i * 2) % steps == 0 else 0.72)
            v = vel * accent * float(self.rng.uniform(0.9, 1.05))
            if inst == "lute":
                note = ins.lute(dsp.midi_hz(m), v, seed=i, dur=step * (3 if i % 3 == 0 else 1.6))
            else:
                note = ins.harp(dsp.midi_hz(m), v, seed=i + int(bstart), damp=chord_end - t + 0.2)
            p = -0.35 + 0.5 * (m - 48) / 26.0
            dsp.mix_at(buf, dsp.pan(note, p), dsp.n_of(t))

    def _perc(self, buf, bstart, pattern, vel):
        for beat, inst, v in PERC[pattern]:
            t = bstart + beat * self.spb + self._jit(6)
            vv = v * vel * float(self.rng.uniform(0.85, 1.1))
            if inst == "drum":
                s, p = ins.frame_drum(vv * 0.22, seed=int(t * 7)), 0.0
            elif inst == "tamb":
                s, p = ins.tambourine(vv * 0.2, seed=int(t * 7)), 0.35
            else:
                s, p = ins.shaker(vv * 0.5, seed=int(t * 13)), 0.4
            dsp.mix_at(buf, dsp.pan(s, p), dsp.n_of(t))

    def _line(self, buf, mel, t0, inst, vel, octave, pan):
        t = t0
        nmel = len(mel)
        for i, (m, d) in enumerate(mel):
            dur = d * self.spb
            if m is not None:
                m += 12 * octave
                f = dsp.midi_hz(m)
                # phrase shaping: long notes and phrase peaks a touch louder
                v = vel * (0.9 + 0.1 * min(d, 2.0) / 2.0) * float(self.rng.uniform(0.94, 1.04))
                st = t + self._jit(6)
                nxt_rest = i + 1 >= nmel or mel[i + 1][0] is None
                if inst == "flute":
                    legato = 0.0 if nxt_rest else 0.04
                    note = ins.flute(f, dur + legato - (0.06 if nxt_rest else 0.0), v, seed=i,
                                     attack=min(0.08, max(0.03, dur * 0.25)))
                elif inst == "celesta":
                    note = ins.celesta(f, v, seed=i, t60=2.4)
                elif inst == "horn":
                    note = ins.horn(f, dur * 0.95, v, seed=i)
                elif inst == "lute":
                    note = ins.lute(f, v, seed=i, dur=dur)
                else:
                    note = ins.harp(f, v, seed=i + 300, damp=dur + 0.5)
                dsp.mix_at(buf, dsp.pan(note, pan), dsp.n_of(st))
            t += dur

    def _mix(self, st):
        ir = dsp.make_ir(self.reverb_s, f"hall:{self.name}", damp_hz=5500)
        gains = {"lead": 0.42, "counter": 0.6, "arp": 0.5, "pad": 0.3, "bass": 1.0, "perc": 2.0}
        sends = {"lead": 0.30, "counter": 0.34, "arp": 0.26, "pad": 0.38, "bass": 0.06, "perc": 0.12}
        dry = sum(st[k] * gains[k] for k in st)
        send = sum(st[k] * gains[k] * sends[k] for k in st)
        # gentle tone shaping: tame low-mid mud, add air
        wet = dsp.reverb(send, ir, 1.0, dry=0.0)[:len(dry)]
        mix = dry + wet
        mix = dsp.filt(mix, "peak", 280, 0.9, -1.5)
        mix = dsp.filt(mix, "highshelf", 5000, 0.7, 2.5)
        # trim trailing silence, keep a soft fade on the reverb tail
        mono = np.max(np.abs(mix), axis=1)
        last = int(np.nonzero(mono > 1e-4 * mono.max())[0][-1]) + dsp.n_of(0.2)
        return dsp.fade(mix[:last], 0.0, 1.5)


# --------------------------------------------------------------------------- the tracks

MENU_A_CH = "D | A/C# | Bm | G | D | G | Em7 A | D"
MENU_A = ("F#5:1.5 E5:0.5 D5:1 A4:1 | E5:2 C#5:1 A4:1 | D5:1.5 E5:0.5 F#5:1 B5:1 | A5:3 G5:0.5 F#5:0.5 |"
          "F#5:1.5 E5:0.5 D5:1 F#5:1 | B5:2 A5:1 G5:1 | F#5:1 E5:1 G5:1 C#5:1 | D5:4")
MENU_B_CH = "G | D/F# | Em | Bm | G | D/F# | Em | A"
MENU_B = ("B4:1 D5:1 G5:1.5 F#5:0.5 | F#5:2 A5:1 F#5:1 | E5:1.5 F#5:0.5 G5:1 B5:1 | A5:2 F#5:2 |"
          "G5:1 B5:1 D6:1.5 B5:0.5 | A5:3 F#5:1 | G5:1 F#5:1 E5:1 D5:1 | E5:4")


def song_menu() -> Song:
    s = Song("menu", 76, 4, "D", 11)
    s.section("D | G/D | D | A/C#", arp="flow4", arp_vel=0.45, pad=0.5)
    s.section(MENU_A_CH, melody=MENU_A, arp="flow4", pad=0.55, bass="half4")
    s.section(MENU_B_CH, melody=MENU_B, arp="flow4", pad=0.6, bass="half4", counter="harp", counter_vel=0.3)
    s.section("Bm | G | D | Asus4 A", arp="rise4", arp_vel=0.5, pad=0.5, bass="whole4")
    s.section(MENU_A_CH, melody=MENU_A, lead="celesta", lead_vel=0.5, counter="flute", counter_vel=0.36,
              arp="flow4", arp_vel=0.38, pad=0.55, bass="half4")
    s.section("G | A | D", melody="D5:2 B4:2 | C#5:2 E5:2 | D5:4", arp="slow4", arp_vel=0.4, pad=0.5, bass="whole4", dyn=0.9)
    return s


MORN_A_CH = "D | Bm | G | A | D | Bm | G A | D"
MORN_A = ("A4:1 D5:1 E5:1 F#5:1 | F#5:2 E5:1 D5:1 | D5:1 E5:0.5 F#5:0.5 G5:1 B5:1 | A5:3 -:1 |"
          "A5:1 F#5:1 D5:1 F#5:1 | E5:1.5 D5:0.5 B4:2 | D5:1 E5:1 C#5:1 E5:1 | D5:3 -:1")
MORN_B_CH = "Bm | G | D | A | Bm | G | Em | Asus4 A"
MORN_B = ("F#5:1.5 E5:0.5 D5:1 B4:1 | D5:2 B4:1 G4:1 | A4:1 D5:1 F#5:1 A5:1 | G5:2 E5:2 |"
          "F#5:1.5 G5:0.5 A5:1 B5:1 | D6:2 B5:1 G5:1 | A5:1 G5:1 F#5:1 E5:1 | E5:2 C#5:2")


def song_morning() -> Song:
    s = Song("morning", 88, 4, "D", 21)
    s.section("Dadd9 | G/D | Dadd9 | Asus4 A", arp="flow4", arp_vel=0.42, pad=0.4)
    s.section(MORN_A_CH, melody=MORN_A, arp="flow4", pad=0.45, bass="half4")
    s.section(MORN_A_CH, melody=MORN_A, arp="flow4", pad=0.45, bass="half4", perc="shaker4", perc_vel=0.8,
              counter="harp", counter_vel=0.28)
    s.section(MORN_B_CH, melody=MORN_B, arp="rise4", pad=0.5, bass="half4", perc="light4", perc_vel=0.8)
    s.section("G | D/F# | Em7 | Asus4 A", arp="rise4", arp_vel=0.5, pad=0.45, bass="whole4", perc="shaker4", perc_vel=0.6)
    s.section(MORN_A_CH, melody=MORN_A, lead="harp", lead_vel=0.6, lead_oct=1, lead_pan=0.15,
              arp="flow4", arp_vel=0.35, pad=0.5, bass="half4")
    s.section(MORN_B_CH, melody=MORN_B, arp="rise4", pad=0.5, bass="half4", perc="light4", perc_vel=0.8,
              counter="celesta", counter_vel=0.25, counter_oct=1)
    s.section("G | A | Bm G | D", melody="B4:2 D5:2 | C#5:2 E5:2 | F#5:2 G5:1 E5:1 | D5:4",
              arp="slow4", arp_vel=0.4, pad=0.45, bass="whole4", dyn=0.9)
    return s


DAY_A_CH = "G | C | G | D | G | C | Am D | G"
DAY_A = ("D5:2 G5:1 B5:2 A5:1 | G5:2 E5:1 C5:3 | D5:2 G5:1 B5:2 D6:1 | A5:3 F#5:3 |"
         "B5:2 A5:1 G5:2 B5:1 | C6:2 B5:1 A5:2 G5:1 | E5:2 C5:1 F#5:2 A5:1 | G5:6")
DAY_B_CH = "Em | C | G | D | Em | C | Am | D"
DAY_B = ("B5:3 G5:2 E5:1 | E5:2 G5:1 C6:3 | B5:2 A5:1 G5:2 D5:1 | F#5:2 E5:1 D5:3 |"
         "E5:2 F#5:1 G5:2 A5:1 | G5:2 E5:1 C5:3 | E5:2 A5:1 C6:2 B5:1 | A5:6")


def song_day() -> Song:
    s = Song("day", 176, 6, "G", 31, reverb_s=2.0)
    s.section("G | C | G | D", arp="jig6", arp_inst="lute", arp_vel=0.5, perc="jig6", perc_vel=0.7, bass="jig6")
    s.section(DAY_A_CH, melody=DAY_A, arp="jig6", arp_inst="lute", arp_vel=0.48, perc="jig6", bass="jig6", pad=0.25)
    s.section(DAY_A_CH, melody=DAY_A, arp="jig6", arp_inst="lute", arp_vel=0.48, perc="jig6tamb", bass="jig6",
              pad=0.25, counter="harp", counter_vel=0.3, counter_min=2.0)
    s.section(DAY_B_CH, melody=DAY_B, arp="jig6", arp_inst="lute", arp_vel=0.48, perc="jig6", bass="jig6", pad=0.35)
    s.section("Em | C | Am | D", arp="jig6", arp_inst="lute", arp_vel=0.5, perc="jig6", perc_vel=0.8, bass="jig6", pad=0.3)
    s.section(DAY_A_CH, melody=DAY_A, lead="harp", lead_vel=0.62, lead_pan=0.12, arp="jig6", arp_inst="lute",
              arp_vel=0.42, perc="jig6", perc_vel=0.8, bass="jig6", pad=0.3)
    s.section(DAY_B_CH, melody=DAY_B, arp="jig6", arp_inst="lute", arp_vel=0.48, perc="jig6tamb", bass="jig6", pad=0.35,
              counter="harp", counter_vel=0.3, counter_min=2.0)
    s.section(DAY_A_CH, melody=DAY_A, arp="jig6", arp_inst="lute", arp_vel=0.48, perc="jig6", bass="jig6", pad=0.25)
    s.section("C | D | G | G", melody="E5:2 G5:1 C6:3 | B5:2 A5:1 F#5:3 | G5:6 | -:6",
              arp="jig6", arp_inst="lute", arp_vel=0.42, perc="jig6", perc_vel=0.6, bass="jig6", pad=0.3, dyn=0.9)
    return s


EVE_A_CH = "Bm | G | D | A | Bm | G | Em | F#"
EVE_A = ("F#4:1 B4:1 C#5:1 D5:1 | D5:2 C#5:1 B4:1 | A4:2 F#4:1 A4:1 | E5:3 -:1 |"
         "F#4:1 B4:1 D5:1 F#5:1 | G5:2 F#5:1 E5:1 | D5:1.5 C#5:0.5 B4:1 G4:1 | A#4:2 C#5:2")
EVE_B_CH = "D | A/C# | G/B | D/A | G | D/F# | Em | A"
EVE_B = ("F#5:2 E5:1 D5:1 | E5:2 A4:2 | B4:1 D5:1 G5:1 F#5:1 | F#5:2 -:1 A4:1 |"
         "B4:1.5 C#5:0.5 D5:1 G5:1 | F#5:2 E5:1 D5:1 | E5:1 D5:1 B4:1 G4:1 | A4:4")


def song_evening() -> Song:
    s = Song("evening", 68, 4, "Bm", 41, reverb_s=3.0)
    s.section("Bm | G | D | F#sus4 F#", arp="slow4", arp_vel=0.45, pad=0.55, bass="whole4", bass_inst="cello")
    s.section(EVE_A_CH, melody=EVE_A, arp="flow4", arp_vel=0.4, pad=0.55, bass="whole4", bass_inst="cello")
    s.section(EVE_B_CH, melody=EVE_B, arp="flow4", arp_vel=0.42, pad=0.6, bass="whole4", bass_inst="cello")
    s.section(EVE_A_CH, melody=EVE_A, counter="harp", counter_vel=0.32, arp="slow4", arp_vel=0.38, pad=0.55,
              bass="whole4", bass_inst="cello")
    s.section("G | D/F# | Em | F#", arp="rise4", arp_vel=0.45, pad=0.5, bass="whole4", bass_inst="cello")
    s.section(EVE_B_CH, melody=EVE_B, lead="harp", lead_vel=0.6, lead_oct=1, counter="flute", counter_vel=0.3,
              counter_min=2.0, arp="slow4", arp_vel=0.35, pad=0.6, bass="whole4", bass_inst="cello", scale="D")
    s.section("G | Em7 F#sus4 | Bm", melody="D5:2 B4:2 | E5:2 C#5:2 | B4:4", arp="slow4", arp_vel=0.35,
              pad=0.5, bass="whole4", bass_inst="cello", dyn=0.85)
    return s


NIGHT_A_CH = "Dmaj7 | E/D | Dmaj7 | Bm7 | Gmaj7 | F#m7 | Em7 | Asus4"
NIGHT_A = "A5:2 F#5:1 | G#5:2 E5:1 | F#5:1 A5:1 C#6:1 | D6:2 B5:1 | B5:2 A5:1 | A5:1 F#5:1 E5:1 | G5:2 D5:1 | E5:3"
NIGHT_B_CH = "Bm | G | D | A | Bm | Gmaj7 | Em7 | A"
NIGHT_B = "F#5:1 B5:1 D6:1 | D6:2 B5:1 | A5:2 F#5:1 | E5:3 | D5:1 F#5:1 B5:1 | A5:2 F#5:1 | G5:1 F#5:1 E5:1 | E5:2 C#5:1"


def song_night() -> Song:
    s = Song("night", 60, 3, "Dlyd", 51, reverb_s=3.6)
    s.section("Dmaj7 | E/D | Dmaj7 | E/D", pad=0.55, arp="sparse3", arp_vel=0.35, bass="whole3", pad_center=58)
    s.section(NIGHT_A_CH, melody=NIGHT_A, lead="celesta", lead_vel=0.5, arp="night3", arp_vel=0.32, pad=0.5,
              bass="whole3", pad_center=58)
    s.section(NIGHT_A_CH, melody=NIGHT_A, lead="flute", lead_vel=0.45, counter="celesta", counter_vel=0.22,
              counter_steps=-2, arp="night3", arp_vel=0.3, pad=0.5, bass="whole3", pad_center=58)
    s.section(NIGHT_B_CH, melody=NIGHT_B, lead="celesta", lead_vel=0.5, arp="night3", arp_vel=0.32, pad=0.55,
              bass="whole3", pad_center=58, scale="D")
    s.section("Gmaj7 | F#m7 | Em7 | Asus4", pad=0.55, arp="sparse3", arp_vel=0.35, bass="whole3", pad_center=58)
    s.section(NIGHT_B_CH, melody=NIGHT_B, lead="flute", lead_vel=0.45, arp="night3", arp_vel=0.3, pad=0.55,
              bass="whole3", pad_center=58, scale="D")
    s.section(NIGHT_A_CH, melody=NIGHT_A, lead="celesta", lead_vel=0.5, counter="harp", counter_vel=0.22,
              arp="sparse3", arp_vel=0.3, pad=0.5, bass="whole3", pad_center=58)
    s.section("Gmaj7 | A | Dmaj7 | Dmaj7", melody="B5:2 A5:1 | A5:2 E5:1 | F#5:3 | -:3", lead="celesta",
              lead_vel=0.45, pad=0.5, arp="sparse3", arp_vel=0.3, bass="whole3", pad_center=58, dyn=0.85)
    return s


TRACKS = {"menu": song_menu, "morning": song_morning, "day": song_day, "evening": song_evening, "night": song_night}


# --------------------------------------------------------------------------- stingers

def _place(buf, x, t, p=0.0, g=1.0):
    dsp.mix_at(buf, x if x.ndim == 2 else dsp.pan(x, p), dsp.n_of(t), g)


def _finish_stinger(buf, name, reverb_s=2.4, wet=0.3):
    ir = dsp.make_ir(reverb_s, f"sting:{name}")
    out = dsp.reverb(buf, ir, wet)
    mono = np.max(np.abs(out), axis=1)
    last = int(np.nonzero(mono > 2e-4 * mono.max())[0][-1])
    return dsp.fade(out[:last], 0.0, 0.6)


def sting_tier_up() -> np.ndarray:
    buf = np.zeros((dsp.n_of(8), 2))
    # harp glissando up two octaves of D major
    scale = [62, 64, 66, 67, 69, 71, 73, 74, 76, 78, 79, 81, 83, 85, 86]
    for i, m in enumerate(scale):
        _place(buf, ins.harp(dsp.midi_hz(m), 0.35 + 0.02 * i, seed=i), 0.05 + i * 0.045, -0.4 + i * 0.05)
    spb = 60 / 100
    t = 0.75
    lead = [("A4", 0.5), ("D5", 0.5), ("F#5", 0.5), ("A5", 3.0)]
    harm = [("F#4", 0.5), ("A4", 0.5), ("D5", 0.5), ("F#5", 3.0)]
    for (a, d), (b, _) in zip(lead, harm):
        _place(buf, ins.horn(dsp.hz(a), d * spb * 0.95, 0.6), t, 0.15)
        _place(buf, ins.horn(dsp.hz(b), d * spb * 0.95, 0.42, seed=7), t + 0.01, -0.15)
        t += d * spb
    hit = 0.75 + 1.5 * spb
    for k in range(10):  # soft drum roll into the arrival
        _place(buf, ins.frame_drum(0.15 + 0.04 * k, seed=k, pitch=110), 0.75 + k * 0.045)
    _place(buf, ins.frame_drum(0.75, seed=99, pitch=80, muffle=1.6), hit)
    _place(buf, ins.pad([dsp.hz(n) for n in ("D3", "A3", "D4", "F#4")], 2.6, 0.45, attack=0.4, release=1.6), hit - 0.1)
    for k, n in enumerate(("D6", "F#6", "A6")):
        _place(buf, ins.celesta(dsp.hz(n), 0.25, seed=k), hit + 0.15 + k * 0.12, 0.3)
    _place(buf, ins.bass(dsp.hz("D2"), 2.4, 0.5), hit)
    return _finish_stinger(buf, "tier_up")


def sting_wedding() -> np.ndarray:
    buf = np.zeros((dsp.n_of(10), 2))
    peal = ["D6", "B5", "A5", "F#5", "E5", "D5"]
    for rnd in range(2):
        for i, n in enumerate(peal):
            t = 0.1 + rnd * 2.0 + i * 0.3
            _place(buf, ins.bell(dsp.hz(n) * 1.0, 0.32, seed=i, length=3.5, t60_scale=0.45), t, -0.5 + i * 0.2)
    spb = 60 / 84
    t = 0.9
    for n, d in (("F#5", 1), ("A5", 1), ("D6", 1.5), ("C#6", 0.5), ("D6", 3)):
        _place(buf, ins.flute(dsp.hz(n), d * spb, 0.42, seed=int(t * 10)), t, 0.1)
        t += d * spb
    _place(buf, ins.pad([dsp.hz(n) for n in ("D3", "A3", "F#4", "A4")], 5.0, 0.35, attack=1.0), 0.6)
    for i, m in enumerate([50, 57, 62, 66, 69, 74]):
        _place(buf, ins.harp(dsp.midi_hz(m), 0.3, seed=i), 0.9 + 4 * spb + i * 0.06, -0.3 + i * 0.1)
    return _finish_stinger(buf, "wedding", 2.8, 0.32)


def sting_birth() -> np.ndarray:
    buf = np.zeros((dsp.n_of(12), 2))
    spb = 60 / 100
    t = 0.2
    mel = [("F#5", 1), ("A5", 1), ("D6", 1), ("C#6", 2), ("A5", 1), ("B5", 1), ("G5", 1), ("E5", 1), ("D5", 3)]
    for i, (n, d) in enumerate(mel):
        _place(buf, ins.celesta(dsp.hz(n), 0.42, seed=i, t60=2.6), t, 0.12)
        t += d * spb
    chords = [("D3", "F#3", "A3"), ("A2", "E3", "C#4"), ("G2", "D3", "B3"), ("D3", "A3", "F#4")]
    for k, ch in enumerate(chords):
        _place(buf, ins.pad([dsp.hz(n) for n in ch], 3 * spb, 0.22, attack=0.5, release=1.4), 0.2 + k * 3 * spb)
        _place(buf, ins.harp(dsp.hz(ch[0]) * 2, 0.22, seed=k), 0.2 + k * 3 * spb, -0.3)
    return _finish_stinger(buf, "birth", 2.6, 0.35)


def sting_funeral() -> np.ndarray:
    buf = np.zeros((dsp.n_of(13), 2))
    _place(buf, ins.bell(dsp.hz("B3"), 0.5, seed=3, length=7.0), 0.05, -0.2)
    spb = 60 / 68
    _place(buf, ins.pad([dsp.hz(n) for n in ("B2", "F#3", "B3", "D4")], 4 * spb, 0.4, attack=1.4), 0.4)
    _place(buf, ins.pad([dsp.hz(n) for n in ("G2", "D3", "B3", "E4")], 2 * spb, 0.38, attack=0.8), 0.4 + 4 * spb)
    _place(buf, ins.pad([dsp.hz(n) for n in ("F#2", "C#3", "A#3", "F#4")], 2 * spb, 0.36, attack=0.8), 0.4 + 6 * spb)
    _place(buf, ins.pad([dsp.hz(n) for n in ("B2", "F#3", "B3", "D4")], 3 * spb, 0.34, attack=0.8), 0.4 + 8 * spb)
    _place(buf, ins.cello(dsp.hz("B2"), 8 * spb, 0.4), 0.4)
    t = 1.6
    for n, d in (("F#5", 1.5), ("E5", 0.5), ("D5", 1), ("C#5", 1), ("D5", 1), ("C#5", 0.5), ("A#4", 0.5), ("B4", 3)):
        _place(buf, ins.flute(dsp.hz(n), d * spb * 0.98, 0.38, seed=int(t * 10), vib=0.004), t, 0.1)
        t += d * spb
    return _finish_stinger(buf, "funeral", 3.4, 0.36)


def sting_festival() -> np.ndarray:
    buf = np.zeros((dsp.n_of(9), 2))
    e = 60 / 200  # eighth
    t = 0.1
    for i, (n, d) in enumerate((("D5", 1), ("G5", 1), ("B5", 1), ("D6", 2), ("B5", 1), ("C6", 1), ("A5", 1), ("F#5", 1),
                                ("G5", 3), ("-", 3))):
        if n != "-":
            _place(buf, ins.flute(dsp.hz(n), d * e * 1.02, 0.42, seed=i, attack=0.03), t, 0.1)
        t += d * e
    for bar, ch in enumerate([("G", "B", "D"), ("D", "F#", "A"), ("G", "B", "D")]):
        for k in range(2):
            st = 0.1 + bar * 6 * e + k * 3 * e
            for j, n in enumerate(ch):
                _place(buf, ins.lute(dsp.hz(n + "4"), 0.3, seed=j, dur=2 * e), st + j * 0.012, -0.3)
            _place(buf, ins.frame_drum(0.55 if k == 0 else 0.4, seed=bar * 2 + k), st)
            _place(buf, ins.tambourine(0.25, seed=bar * 2 + k), st + 3 * e * 0.66, 0.35)
    _place(buf, ins.bass(dsp.hz("G2"), 1.5, 0.45), 0.1)
    _place(buf, ins.bass(dsp.hz("D2"), 1.5, 0.45), 0.1 + 6 * e)
    _place(buf, ins.bass(dsp.hz("G2"), 2.0, 0.45), 0.1 + 12 * e)
    return _finish_stinger(buf, "festival", 1.8, 0.22)


STINGERS = {"sting_tier_up": sting_tier_up, "sting_wedding": sting_wedding, "sting_birth": sting_birth,
            "sting_funeral": sting_funeral, "sting_festival": sting_festival}

# loudness targets (docs/specs/audio.md §3)
TRACK_LUFS = -18.0
STING_LUFS = -17.0


def build(names=None, out=OUT, verbose=True) -> dict:
    hashes = {}
    for name, fn in TRACKS.items():
        if names and name not in names:
            continue
        song = fn()
        x = dsp.master(song.render(), TRACK_LUFS, -1.0)
        hashes[f"music/{name}.ogg"] = dsp.write_audio(os.path.join(out, f"{name}.ogg"), x, quality=4)
        if verbose:
            print(f"  music/{name}.ogg  {len(x) / SR:6.1f} s")
    for name, fn in STINGERS.items():
        if names and name not in names:
            continue
        x = dsp.master(fn(), STING_LUFS, -1.0, comp=False)
        hashes[f"music/{name}.ogg"] = dsp.write_audio(os.path.join(out, f"{name}.ogg"), x, quality=4)
        if verbose:
            print(f"  music/{name}.ogg  {len(x) / SR:6.1f} s")
    return hashes


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--only", default="")
    ap.add_argument("--out", default=OUT)
    a = ap.parse_args()
    build([s for s in a.only.split(",") if s], a.out)
