#!/usr/bin/env python3
"""Rendered frame-time benchmark of the valley in a grown town (tools/screenshot_bench.gd).

Takes the GPU lock (docs/specs/README.md section 5) for the whole run and
gives every Godot instance a temporary user data dir with AI disabled, so the
player's settings, saves and local model are never touched. The grown town is
cached in the system temp folder and reused by later runs. By default the
game runs borderless fullscreen at the desktop resolution, as players do, and
--render sets the 3D render resolution (FSR upscaling, Settings.render_height).

  python godot/tools/screenshot_bench.py --matrix          # the full matrix, see below
  python godot/tools/screenshot_bench.py [--presets high,medium] [--render 1080,1440]
         [--phases 1x,10x,10x_wide,night_10x] [--secs 10] [--people 119] [--load N]
         [--gpu-room off|balanced|strong] [--res WxH] [key=value ...]
         (key=value goes to the GDScript tool, e.g. overrides={"sdfgi":false})
  python godot/tools/screenshot_bench.py --share           # game + local Ollama model only
  python godot/tools/screenshot_bench.py --screens wide,golden,night,street --shots DIR [--prefix before_]

--matrix: every preset (low, medium, high, ultra) at every render resolution
(720, 800, 1080, 1440, 2160 lines) with 12/8/4/3 copies of the view per frame
(full GPU clocks; still capped at 60 fps), printing the GPU time per view and the
estimated fps on the reference cards (Steam Deck, GTX 1060 / RX 580, RTX 3060
/ RX 7600); then the model-sharing runs: the Ollama model alone, and the game
(High 1440p, High 4K, Ultra 1440p; GPU budget off and balanced) while the
model answers 220-token prompts; the model is unloaded afterwards
(keep_alive 0).

Every row: fps (capped at 60), frame times, GPU and CPU render time,
main-thread and per-layer view time, draw calls, frame spikes with their
cause, the Godot process's GPU utilisation from the Windows counters
(GPU Engine Utilization Percentage) and, in sharing runs, the model's tok/s.
"""
from __future__ import annotations

import argparse
import queue
import json
import os
import shutil
import subprocess
import sys
import tempfile
import threading
import time
import urllib.request
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent / "qa"))
sys.dont_write_bytecode = True
from run_qa import ROOT, GpuLock, godot_exe  # noqa: E402

COUNTER_PS = (
    "$ErrorActionPreference='SilentlyContinue';"
    "while($true){"
    "$s=(Get-Counter '\\GPU Engine(*engtype_3D)\\Utilization Percentage').CounterSamples;"
    "$ids=@({PID})+@(Get-CimInstance Win32_Process -Filter 'ParentProcessId={PID}'|ForEach-Object{$_.ProcessId});"
    "$g=($s|Where-Object{$n=$_.InstanceName;($ids|Where-Object{$n -like ('pid_'+$_+'_*')}).Count -gt 0}|Measure-Object CookedValue -Sum).Sum;"
    "$t=($s|Measure-Object CookedValue -Sum).Sum;"
    "[Console]::Out.WriteLine(('GPU {0:F1} {1:F1}' -f [double]$g,[double]$t));[Console]::Out.Flush()}"
)


class GpuCounters:
    """Samples the Windows GPU engine counters about once a second for a pid and
    its children (the console Godot executable starts the real one as a child)."""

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


## Full matrix (graphics.md §5): every preset at every 3D render resolution
## (borderless fullscreen at the desktop resolution, FSR upscaling), with
## load copies for full GPU clocks and the weak-GPU estimate.
MATRIX_PRESETS = ["low", "medium", "high", "ultra"]
MATRIX_RENDERS = [720, 800, 1080, 1440, 2160]
## Copies per frame so the card reaches full clocks (light presets need more).
MATRIX_LOAD = {"low": 12, "medium": 8, "high": 4, "ultra": 3}
## Model-sharing runs: (preset, render height) with the GPU budget off and balanced.
SHARE_RUNS = [("high", 1440), ("high", 2160), ("ultra", 1440)]
OLLAMA = "http://127.0.0.1:11434"
SHARE_PROMPT = "Write a short story (about 200 words) about a village baker who finds a lost goat."


class ModelLoad:
    """Keeps a local Ollama model generating 220-token answers; records tok/s."""

    def __init__(self, model: str) -> None:
        self.model = model
        self.rates: list[float] = []
        self.stop = threading.Event()
        self.thread: threading.Thread | None = None

    def generate(self) -> float:
        body = json.dumps({"model": self.model, "prompt": SHARE_PROMPT, "stream": False, "think": False,
                           "options": {"num_predict": 220}}).encode()
        req = urllib.request.Request(OLLAMA + "/api/generate", body, {"Content-Type": "application/json"})
        with urllib.request.urlopen(req, timeout=300) as r:
            d = json.loads(r.read())
        return float(d["eval_count"]) / (float(d["eval_duration"]) / 1e9)

    def start(self) -> None:
        self.rates.clear()
        self.stop.clear()

        def loop() -> None:
            while not self.stop.is_set():
                try:
                    self.rates.append(self.generate())
                except OSError:
                    time.sleep(1.0)
        self.thread = threading.Thread(target=loop, daemon=True)
        self.thread.start()

    def finish(self) -> float:
        self.stop.set()
        if self.thread is not None:
            self.thread.join(timeout=300)
        return sum(self.rates) / len(self.rates) if self.rates else 0.0

    def unload(self) -> None:
        body = json.dumps({"model": self.model, "keep_alive": 0}).encode()
        try:
            urllib.request.urlopen(urllib.request.Request(OLLAMA + "/api/generate", body,
                                                          {"Content-Type": "application/json"}), timeout=60).read()
            print(f"[bench] model {self.model} unloaded (keep_alive 0)", flush=True)
        except OSError as e:
            print(f"[bench] could not unload {self.model}: {e}", flush=True)


def run(preset: str, a: argparse.Namespace, render: int = 0, gpu_room: str | None = None,
        on_measure=None) -> list[str]:
    data = Path(tempfile.mkdtemp(prefix="genesis-bench-"))
    user = data / "Godot" / "app_userdata" / "GENESIS"
    user.mkdir(parents=True, exist_ok=True)
    overrides = "{}"
    for x in a.extra:
        if x.startswith("overrides="):
            overrides = x.split("=", 1)[1]
    room = gpu_room or a.gpu_room
    # Settings loads this file after the tool has started, so the preset,
    # overrides, render resolution and GPU budget go in here.
    (user / "settings.cfg").write_text(
        f'[graphics]\npreset="{preset}"\noverrides={overrides}\ngpu_room="{room}"\nrender_height={render}\n\n'
        '[ai]\nconfig={"provider": "disabled"}\n\n[gameplay]\nedge_pan=false\n', encoding="utf-8")
    env = dict(os.environ)
    env["APPDATA"] = str(data)
    env["XDG_DATA_HOME"] = str(data)
    env["GENESIS_QA"] = "1"   # no background frame-rate throttle (graphics.md §1)
    cache = Path(tempfile.gettempdir()) / f"genesis-bench-town-{a.people}.world"
    size = [f"size={a.res}"] if a.res else []
    engine = a.engine_args.split() if a.engine_args else []
    if a.screens:
        # Fixed, deterministic shots of the cached town (clock stopped) with tools/screenshot.gd.
        out = Path(a.shots or tempfile.mkdtemp(prefix="genesis-shots-")).resolve()
        out.mkdir(parents=True, exist_ok=True)
        cmd = [godot_exe()] + engine + ["--path", str(ROOT), "-s", "res://tools/screenshot.gd", "--", f"preset={preset}",
               f"size={a.res or '3840x2054'}", f"shots={a.screens}", f"world=file:{cache}", f"out={out}",
               "format=jpg", f"prefix={a.prefix}{preset}_"] + [x for x in a.extra if not x.startswith("overrides=")]
    else:
        cmd = [godot_exe()] + engine + ["--path", str(ROOT), "-s", "res://tools/screenshot_bench.gd", "--",
               f"preset={preset}", f"phases={a.phases}", f"secs={a.secs}",
               f"people={a.people}", f"cache={cache}"] + size + list(a.extra)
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
        # Godot's output is drained by its own thread: a slow hook (waiting
        # for the model's current answer) must never block Godot on a full
        # stdout pipe (that showed up as 1-2 s "frames" in the share runs).
        lines: queue.Queue[str | None] = queue.Queue()

        def drain(out=proc.stdout) -> None:
            for ln in out:
                lines.put(ln)
            lines.put(None)
        threading.Thread(target=drain, daemon=True).start()
        for line in iter(lines.get, None):
            line = line.rstrip("\n")
            if line.startswith("BENCH measure "):
                if counters is not None:
                    counters.phase = line.split()[-1]
                if on_measure is not None:
                    on_measure(True)
            elif line.startswith("BENCH end "):
                phase = line.split()[-1]
                extra = ""
                if on_measure is not None:
                    extra = on_measure(False) or ""
                if counters is not None:
                    counters.phase = ""
                    extra = counters.summary(phase) + extra
                print(f"BENCH   {extra}", flush=True)
                if rows:
                    rows[-1] += " | " + extra
                continue
            if line.startswith("BENCH   estimate"):
                rows.append(line)
            if line.startswith("BENCH") or line.startswith("saved ") or "ERROR" in line or "WARNING" in line:
                print(line, flush=True)
            if "Failed to load script" in line or "Parse Error" in line:
                proc.kill()   # a -s tool with a broken script never quits by itself
            if line.startswith("BENCH ") and " fps " in line:
                rows.append(f"[budget {room}] " + line if gpu_room else line)
        proc.wait(timeout=a.timeout)
    finally:
        watchdog.cancel()
        if proc.poll() is None:
            proc.kill()
        if counters is not None:
            counters.stop()
        shutil.rmtree(data, ignore_errors=True)
    return rows


def share_runs(a: argparse.Namespace) -> list[str]:
    """Game + local model on one GPU: model alone, then each run with the budget off and balanced."""
    rows: list[str] = []
    model = ModelLoad(a.model)
    try:
        model.generate()   # load / warm up
        alone = [model.generate() for _ in range(3)]
        rows.append(f"SHARE model alone: {sum(alone) / len(alone):.1f} tok/s ({a.model})")
        print(rows[-1], flush=True)

        def hook(start: bool) -> str:
            if start:
                model.start()
                return ""
            return f" | model {model.finish():.1f} tok/s"
        runs = SHARE_RUNS
        if a.share_runs:
            runs = [(x.split(":")[0], int(x.split(":")[1])) for x in a.share_runs.split(",")]
        for preset, render in runs:
            for room in ["off", "balanced"]:
                rows += run(preset, a, render, room, hook)
    finally:
        model.unload()
    return rows


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("extra", nargs="*")
    ap.add_argument("--presets", default="high")
    ap.add_argument("--res", default="", help="WxH borderless window (default: fullscreen at the desktop resolution)")
    ap.add_argument("--render", default="0", help="3D render heights, comma separated (0 = native), e.g. 1080,1440")
    ap.add_argument("--phases", default="1x,10x,10x_wide,night_10x")
    ap.add_argument("--secs", type=float, default=10.0)
    ap.add_argument("--people", type=int, default=119)
    ap.add_argument("--gpu-room", default="off", choices=["off", "balanced", "strong"])
    ap.add_argument("--shots", default="", help="folder for screenshots (bench: one per phase)")
    ap.add_argument("--screens", default="", help="instead of the benchmark: fixed shots with tools/screenshot.gd, "
                    "e.g. wide,golden,night,street,market")
    ap.add_argument("--prefix", default="", help="file name prefix for --screens")
    ap.add_argument("--timeout", type=float, default=1800.0)
    ap.add_argument("--load", type=int, default=0, help="copies of the view per frame (full GPU clocks, weak-GPU estimate)")
    ap.add_argument("--matrix", action="store_true",
                    help="every preset x render resolution with --load copies (default 4) and the weak-GPU estimate, "
                    "then the model-sharing runs (unless --no-share)")
    ap.add_argument("--share", action="store_true", help="only the model-sharing runs")
    ap.add_argument("--share-runs", default="", help="preset:render pairs for the sharing runs, e.g. ultra:1440,high:1440")
    ap.add_argument("--no-share", action="store_true")
    ap.add_argument("--model", default="qwen3.5:9b-q4_K_M", help="Ollama model for the sharing runs")
    ap.add_argument("--engine-args", default="", help='extra Godot arguments, e.g. "--rendering-method mobile"')
    ap.add_argument("--project-override", action="append", default=[],
                    help="section/key=value for a temporary godot/override.cfg (removed afterwards), "
                    "e.g. rendering/driver/depth_prepass/enable=false")
    a = ap.parse_args()
    rows: list[str] = []
    override = ROOT / "override.cfg"
    if a.project_override:
        if override.exists():
            print("[bench] godot/override.cfg exists already; not touching it", flush=True)
            return 1
        sections: dict[str, list[str]] = {}
        for item in a.project_override:
            key, value = item.split("=", 1)
            sec, _, name = key.partition("/")
            sections.setdefault(sec, []).append(f"{name}={value}")
        nl = chr(10)
        lines = [f"[{sec}]{nl}" + nl.join(v) + nl + nl for sec, v in sections.items()]
        override.write_text("".join(lines), encoding="utf-8")
    try:
        rows = _runs(a, ap)
    finally:
        if a.project_override:
            override.unlink(missing_ok=True)
    print("[bench] summary")
    for r in rows:
        print(r)
    return 0 if rows or a.screens else 1


def _runs(a: argparse.Namespace, ap: argparse.ArgumentParser) -> list[str]:
    rows: list[str] = []
    with GpuLock("VIEW", True):
        if a.matrix:
            base_extra = list(a.extra)
            if a.phases == ap.get_default("phases"):
                a.phases = "1x,10x_wide"
            for preset in MATRIX_PRESETS:
                a.extra = base_extra + [f"load={a.load if a.load > 1 else MATRIX_LOAD[preset]}"]
                for render in MATRIX_RENDERS:
                    rows += run(preset, a, render)
            a.extra = base_extra
        if a.share or (a.matrix and not a.no_share):
            if a.phases in (ap.get_default("phases"), "1x,10x_wide"):
                a.phases = "1x,10x"
            a.secs = max(a.secs, 20.0)
            rows += share_runs(a)
        if not a.matrix and not a.share:
            if a.load > 1:
                a.extra.append(f"load={a.load}")
            for preset in a.presets.split(","):
                for render in [int(x) for x in a.render.split(",")]:
                    rows += run(preset, a, render)
    return rows


if __name__ == "__main__":
    sys.exit(main())
