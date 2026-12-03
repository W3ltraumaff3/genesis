#!/usr/bin/env python3
"""Rendered frame-time benchmark of the valley in a grown town (tools/screenshot_bench.gd).

Takes the GPU lock (docs/specs/README.md section 5) for the whole run and
gives every Godot instance a temporary user data dir with AI disabled, so the
player's settings, saves and local model are never touched. The grown town is
cached in the system temp folder and reused by later runs.

  python godot/tools/screenshot_bench.py [--presets high,medium] [--res 3840x2054]
         [--phases 1x,10x,10x_wide,night_10x] [--secs 10] [--people 119] [--shots DIR]
         [--gpu-room off|balanced|strong] [key=value ...]
         (key=value goes to the GDScript tool, e.g. overrides={"sdfgi":false})
  python godot/tools/screenshot_bench.py --screens wide,golden,night,street --shots DIR [--prefix before_]

Prints one BENCH row per preset and phase: fps (capped at 60), frame times,
GPU and CPU render times (the headroom under the cap), process and view
script time, draw calls and frame spikes; on Windows also the GPU utilisation
of the Godot process (sum of its 3D engine counters, like Task Manager) and
of all processes, from `\\GPU Engine(*)\\Utilization Percentage`.
"""
from __future__ import annotations

import argparse
import os
import shutil
import subprocess
import sys
import tempfile
import threading
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent / "qa"))
sys.dont_write_bytecode = True
from run_qa import ROOT, GpuLock, godot_exe  # noqa: E402

COUNTER_PS = (
    "$ErrorActionPreference='SilentlyContinue';"
    "while($true){"
    "$s=(Get-Counter '\\GPU Engine(*engtype_3D)\\Utilization Percentage').CounterSamples;"
    "$g=($s|Where-Object{$_.InstanceName -like 'pid_{PID}_*'}|Measure-Object CookedValue -Sum).Sum;"
    "$t=($s|Measure-Object CookedValue -Sum).Sum;"
    "[Console]::Out.WriteLine(('GPU {0:F1} {1:F1}' -f [double]$g,[double]$t));[Console]::Out.Flush()}"
)


class GpuCounters:
    """Samples the Windows GPU engine counters about once a second for a pid."""

    def __init__(self, pid: int) -> None:
        self.phase = ""
        self.samples: dict[str, list[tuple[float, float]]] = {}
        self.proc: subprocess.Popen[str] | None = None
        if sys.platform != "win32":
            return
        self.proc = subprocess.Popen(["powershell", "-NoProfile", "-Command", COUNTER_PS.replace("{PID}", str(pid))],
                                     stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)
        threading.Thread(target=self._read, daemon=True).start()

    def _read(self) -> None:
        assert self.proc is not None and self.proc.stdout is not None
        for line in self.proc.stdout:
            parts = line.split()
            if len(parts) == 3 and parts[0] == "GPU" and self.phase:
                try:
                    self.samples.setdefault(self.phase, []).append((float(parts[1]), float(parts[2])))
                except ValueError:
                    pass

    def stop(self) -> None:
        if self.proc is not None:
            self.proc.kill()

    def summary(self, phase: str) -> str:
        s = self.samples.get(phase, [])
        if not s:
            return "gpu% n/a"
        g = sum(x[0] for x in s) / len(s)
        t = sum(x[1] for x in s) / len(s)
        return f"gpu% godot {min(g, 100.0):5.1f} all {min(t, 100.0):5.1f} ({len(s)} samples)"


def run(preset: str, a: argparse.Namespace) -> list[str]:
    data = Path(tempfile.mkdtemp(prefix="genesis-bench-"))
    user = data / "Godot" / "app_userdata" / "GENESIS"
    user.mkdir(parents=True, exist_ok=True)
    overrides = "{}"
    for x in a.extra:
        if x.startswith("overrides="):
            overrides = x.split("=", 1)[1]
    # Settings loads this file after the tool has started, so the preset,
    # overrides and GPU budget go in here.
    (user / "settings.cfg").write_text(
        f'[graphics]\npreset="{preset}"\noverrides={overrides}\ngpu_room="{a.gpu_room}"\n\n'
        '[ai]\nconfig={"provider": "disabled"}\n\n[gameplay]\nedge_pan=false\n', encoding="utf-8")
    env = dict(os.environ)
    env["APPDATA"] = str(data)
    env["XDG_DATA_HOME"] = str(data)
    env["GENESIS_QA"] = "1"   # no background frame-rate throttle (graphics.md §1)
    cache = Path(tempfile.gettempdir()) / f"genesis-bench-town-{a.people}.world"
    if a.screens:
        # Fixed, deterministic shots of the cached town (clock stopped) with tools/screenshot.gd.
        out = Path(a.shots or tempfile.mkdtemp(prefix="genesis-shots-")).resolve()
        out.mkdir(parents=True, exist_ok=True)
        cmd = [godot_exe(), "--path", str(ROOT), "-s", "res://tools/screenshot.gd", "--", f"preset={preset}",
               f"size={a.res}", f"shots={a.screens}", f"world=file:{cache}", f"out={out}", "format=jpg",
               f"prefix={a.prefix}{preset}_"] + [x for x in a.extra if not x.startswith("overrides=")]
    else:
        cmd = [godot_exe(), "--path", str(ROOT), "-s", "res://tools/screenshot_bench.gd", "--",
               f"preset={preset}", f"size={a.res}", f"phases={a.phases}", f"secs={a.secs}",
               f"people={a.people}", f"cache={cache}"] + list(a.extra)
        if a.shots:
            cmd.append(f"shots={Path(a.shots).resolve()}")
    print("[bench] " + " ".join(cmd), flush=True)
    rows: list[str] = []
    counters: GpuCounters | None = None
    proc = subprocess.Popen(cmd, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
                            encoding="utf-8", errors="replace")
    watchdog = threading.Timer(a.timeout, proc.kill)
    watchdog.start()
    try:
        if not a.screens:
            counters = GpuCounters(proc.pid)
        assert proc.stdout is not None
        for line in proc.stdout:
            line = line.rstrip("\n")
            if counters is not None and line.startswith("BENCH measure "):
                counters.phase = line.split()[-1]
            elif counters is not None and line.startswith("BENCH end "):
                phase = line.split()[-1]
                counters.phase = ""
                summary = f"BENCH   {counters.summary(phase)}"
                print(summary, flush=True)
                if rows:
                    rows[-1] += " | " + counters.summary(phase)
                continue
            if line.startswith("BENCH") or line.startswith("saved ") or "ERROR" in line or "WARNING" in line:
                print(line, flush=True)
            if "Failed to load script" in line or "Parse Error" in line:
                proc.kill()   # a -s tool with a broken script never quits by itself
            if line.startswith("BENCH ") and " fps " in line:
                rows.append(line)
        proc.wait(timeout=a.timeout)
    finally:
        watchdog.cancel()
        if proc.poll() is None:
            proc.kill()
        if counters is not None:
            counters.stop()
        shutil.rmtree(data, ignore_errors=True)
    return rows


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("extra", nargs="*")
    ap.add_argument("--presets", default="high")
    ap.add_argument("--res", default="3840x2054")
    ap.add_argument("--phases", default="1x,10x,10x_wide,night_10x")
    ap.add_argument("--secs", type=float, default=10.0)
    ap.add_argument("--people", type=int, default=119)
    ap.add_argument("--gpu-room", default="off", choices=["off", "balanced", "strong"])
    ap.add_argument("--shots", default="", help="folder for screenshots (bench: one per phase)")
    ap.add_argument("--screens", default="", help="instead of the benchmark: fixed shots with tools/screenshot.gd, "
                    "e.g. wide,golden,night,street,market")
    ap.add_argument("--prefix", default="", help="file name prefix for --screens")
    ap.add_argument("--timeout", type=float, default=1800.0)
    a = ap.parse_args()
    rows: list[str] = []
    with GpuLock("VIEW", True):
        for preset in a.presets.split(","):
            rows += run(preset, a)
    print("[bench] summary")
    for r in rows:
        print(r)
    return 0 if rows or a.screens else 1


if __name__ == "__main__":
    sys.exit(main())
