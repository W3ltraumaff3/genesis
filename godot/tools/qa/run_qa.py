#!/usr/bin/env python3
"""Runs QA playthrough scenarios of the real game (tools/qa/qa_driver.gd).

Every Godot instance gets its own temporary user data directory (APPDATA on
Windows, XDG_DATA_HOME on Linux point into a temp folder), so the player's
own saves, settings and identity are never touched; the folders are deleted
afterwards unless --keep is given. Windowed runs take the GPU lock
(docs/specs/README.md section 5) and release it right after.

  python godot/tools/qa/run_qa.py journey [--out DIR] [--res 1920x1080] [key=value ...]
  python godot/tools/qa/run_qa.py quick preset=big_valley size=384 difficulty=hard days=20
  python godot/tools/qa/run_qa.py settings | robust
  python godot/tools/qa/run_qa.py mp            # host + client (+ late joiner) on this PC
  python godot/tools/qa/run_qa.py mp mode=rivals
  python godot/tools/qa/run_qa.py mp_dedicated  # dedicated server + windowed client
  python godot/tools/qa/run_qa.py tutorial --lock-owner TUTORIAL   # every tutorial chapter

Exit code 0 when every instance reports PASS and no engine error, warning or
leak was printed.
"""
from __future__ import annotations

import argparse
import os
import shutil
import subprocess
import sys
import tempfile
import threading
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]          # godot/
DEFAULT_GODOT = Path.home() / "Downloads" / "Godot_v4.7.2-stable_win64.exe" / "Godot_v4.7.2-stable_win64_console.exe"
LOCK = Path(tempfile.gettempdir()) / "genesis-gpu.lock"
MARKERS = ("SCRIPT ERROR", "ERROR:", "WARNING:", "were leaked at exit", "resources still in use at exit",
           "ObjectDB instances", "Parse Error", "[QA] ISSUE", "[QA] LOG")


class WindowKeeper:
    """Windows only: keeps a QA game window drawing without getting in the way.

    Someone may be using this PC meanwhile. The game window is sent behind
    the other windows (it keeps rendering there), and when it gets minimized
    (a minimized Godot window draws nothing, so screenshots and frame times
    stop) it is restored behind the others, without taking the focus.
    """

    SW_SHOWNOACTIVATE = 4
    HWND_BOTTOM = 1
    FLAGS = 0x0001 | 0x0002 | 0x0010   # SWP_NOSIZE | SWP_NOMOVE | SWP_NOACTIVATE

    def __init__(self, pid: int, front: bool) -> None:
        self.pid = pid
        self.front = front
        self.stop = threading.Event()
        self.ok = sys.platform == "win32"
        if self.ok:
            threading.Thread(target=self._run, daemon=True).start()

    def _windows(self) -> list[int]:
        import ctypes
        from ctypes import wintypes
        user32 = ctypes.windll.user32
        found: list[int] = []

        @ctypes.WINFUNCTYPE(wintypes.BOOL, wintypes.HWND, wintypes.LPARAM)
        def cb(hwnd: int, _lp: int) -> bool:
            pid = wintypes.DWORD()
            user32.GetWindowThreadProcessId(hwnd, ctypes.byref(pid))
            if pid.value == self.pid and user32.IsWindowVisible(hwnd):
                found.append(hwnd)
            return True

        user32.EnumWindows(cb, 0)
        return found

    def _run(self) -> None:
        import ctypes
        user32 = ctypes.windll.user32
        sent_back = False
        while not self.stop.wait(2.0):
            for hwnd in self._windows():
                if user32.IsIconic(hwnd):
                    user32.ShowWindow(hwnd, self.SW_SHOWNOACTIVATE)
                    user32.SetWindowPos(hwnd, self.HWND_BOTTOM, 0, 0, 0, 0, self.FLAGS)
                    print("[run_qa] game window was minimized: restored behind the other windows", flush=True)
                elif not sent_back and not self.front:
                    user32.SetWindowPos(hwnd, self.HWND_BOTTOM, 0, 0, 0, 0, self.FLAGS)
                    sent_back = True


def godot_exe() -> str:
    return os.environ.get("GODOT", str(DEFAULT_GODOT))


class GpuLock:
    def __init__(self, owner: str, enabled: bool) -> None:
        self.owner = owner
        self.enabled = enabled
        self.held = False

    def __enter__(self) -> "GpuLock":
        if not self.enabled:
            return self
        while True:
            try:
                LOCK.mkdir()
                (LOCK / "owner.txt").write_text(self.owner, encoding="utf-8")
                self.held = True
                print(f"[run_qa] GPU lock taken ({LOCK})", flush=True)
                return self
            except FileExistsError:
                who = ""
                try:
                    who = (LOCK / "owner.txt").read_text(encoding="utf-8").strip()
                except OSError:
                    pass
                print(f"[run_qa] GPU lock held by '{who}', retrying in 60 s", flush=True)
                time.sleep(60)

    def __exit__(self, *exc: object) -> None:
        if self.held:
            shutil.rmtree(LOCK, ignore_errors=True)
            print("[run_qa] GPU lock released", flush=True)


class Instance:
    """One Godot process with its own temporary user data dir."""

    def __init__(self, name: str, args: list[str], out_dir: Path, headless: bool = False,
                 prefs: dict[str, dict[str, str]] | None = None, keep: bool = False, data: Path | None = None) -> None:
        self.name = name
        self.args = args
        self.out_dir = out_dir
        self.headless = headless
        self.keep = keep
        self.data = data if data is not None else Path(tempfile.mkdtemp(prefix=f"genesis-qa-{name}-"))
        self.user_dir = self.data / "Godot" / "app_userdata" / "GENESIS"
        self.user_dir.mkdir(parents=True, exist_ok=True)
        if prefs:
            lines = []
            for section, values in prefs.items():
                lines.append(f"[{section}]\n")
                for k, v in values.items():
                    lines.append(f"{k}={v}\n")
                lines.append("\n")
            (self.user_dir / "settings.cfg").write_text("".join(lines), encoding="utf-8")
        self.log_path = out_dir / f"{name}.log"
        self.proc: subprocess.Popen[str] | None = None
        self.lines: list[str] = []
        self._thread: threading.Thread | None = None

    def start(self) -> None:
        env = dict(os.environ)
        env["APPDATA"] = str(self.data)
        env["XDG_DATA_HOME"] = str(self.data)
        env["GENESIS_QA"] = "1"   # no background frame-rate throttle (graphics.md §1)
        cmd = [godot_exe(), "--path", str(ROOT)] + ENGINE_ARGS
        if self.headless:
            cmd.insert(1, "--headless")
        cmd += self.args
        print(f"[run_qa] {self.name}: {' '.join(cmd)}", flush=True)
        self.proc = subprocess.Popen(cmd, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                     text=True, encoding="utf-8", errors="replace")
        self._thread = threading.Thread(target=self._pump, daemon=True)
        self._thread.start()
        if not self.headless:
            self.keeper = WindowKeeper(self.proc.pid, FRONT)

    def _pump(self) -> None:
        assert self.proc is not None and self.proc.stdout is not None
        with open(self.log_path, "w", encoding="utf-8") as f:
            for line in self.proc.stdout:
                f.write(line)
                f.flush()
                self.lines.append(line.rstrip("\n"))
                if line.startswith("[QA]") or "ERROR" in line or "WARNING" in line or "leaked" in line:
                    print(f"  {self.name}| {line.rstrip()}", flush=True)

    def wait(self, timeout: float | None = None) -> int:
        assert self.proc is not None
        try:
            code = self.proc.wait(timeout=timeout)
        except subprocess.TimeoutExpired:
            print(f"[run_qa] {self.name}: timeout, killing", flush=True)
            self.proc.kill()
            code = -9
        if self._thread is not None:
            self._thread.join(timeout=10)
        return code

    def problems(self) -> list[str]:
        return [l for l in self.lines if any(m in l for m in MARKERS)]

    def passed(self) -> bool:
        return any("[QA] RESULT PASS" in l for l in self.lines)

    def cleanup(self) -> None:
        if self.keep:
            print(f"[run_qa] {self.name}: user data kept in {self.data}")
            return
        shutil.rmtree(self.data, ignore_errors=True)


def driver_args(scenario: str, out: Path, res: str, extra: list[str]) -> list[str]:
    return ["--resolution", res, "res://tools/qa/qa_boot.tscn", "--", f"scenario={scenario}", f"out={out}"] + extra


def report(instances: list[Instance], codes: list[int]) -> int:
    bad = 0
    for inst, code in zip(instances, codes):
        probs = inst.problems()
        status = "PASS" if code == 0 and inst.passed() and not probs else "FAIL"
        if status != "PASS":
            bad += 1
        print(f"[run_qa] {inst.name}: exit {code}, {status}, {len(probs)} problem lines, log {inst.log_path}")
        for p in probs[:60]:
            print(f"    {p}")
    return 1 if bad else 0


QA_PREFS = {"gameplay": {"edge_pan": "false"}}
FRONT = False
ENGINE_ARGS: list[str] = []


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("scenario")
    ap.add_argument("extra", nargs="*", help="key=value options for the driver")
    ap.add_argument("--out", default="", help="screenshot/log folder (default: a temp folder)")
    ap.add_argument("--res", default="1920x1080")
    ap.add_argument("--keep", action="store_true", help="keep the temporary user data dirs")
    ap.add_argument("--fresh", action="store_true", help="no pre-seeded preferences (edge pan stays on)")
    ap.add_argument("--timeout", type=float, default=3600.0)
    ap.add_argument("--front", action="store_true", help="leave the game window in front")
    ap.add_argument("--only-main", action="store_true", help="robust: skip the quit-from-every-screen runs")
    ap.add_argument("--verbose", action="store_true", help="Godot --verbose (names leaked objects at exit)")
    ap.add_argument("--lock-owner", default="QA", help="name written to the GPU lock's owner.txt (your stream)")
    ap.add_argument("--ai", choices=["off", "on"], default="off",
                    help="villager AI through a local Ollama (on) or the offline fallback (off, default)")
    a = ap.parse_args()
    global FRONT
    FRONT = a.front
    if a.verbose:
        ENGINE_ARGS.append("--verbose")
    out = Path(a.out) if a.out else Path(tempfile.mkdtemp(prefix="genesis-qa-shots-"))
    out.mkdir(parents=True, exist_ok=True)
    prefs: dict[str, dict[str, str]] | None = None if a.fresh else dict(QA_PREFS)
    if prefs is not None and a.ai == "off":
        prefs["ai"] = {"config": '{"provider": "disabled"}'}
    print(f"[run_qa] output in {out}", flush=True)
    instances: list[Instance] = []
    codes: list[int] = []
    with GpuLock(a.lock_owner, True):
        try:
            if a.scenario in ("mp", "mp_rivals"):
                shutil.rmtree(out / "sync", ignore_errors=True)
                port = "24790"
                extra = list(a.extra) + [f"port={port}"]
                if a.scenario == "mp_rivals" and not any(x.startswith("mode=") for x in extra):
                    extra.append("mode=rivals")
                host = Instance("host", driver_args("mp_host", out / "host", a.res, extra), out, prefs=prefs, keep=a.keep)
                client = Instance("client", driver_args("mp_client", out / "client", a.res, extra), out, prefs=prefs, keep=a.keep)
                late = Instance("late", driver_args("mp_join_late", out / "late", "1280x720", extra), out, prefs=prefs, keep=a.keep)
                instances = [host, client, late]
                host.start()
                time.sleep(4)
                client.start()
                time.sleep(4)
                late.start()
                codes = [i.wait(a.timeout) for i in instances]
            elif a.scenario == "mp_dedicated":
                port = "24791"
                server = Instance("server", ["--", "--server", f"--port={port}", "--name=QA server", "--world=qa_server",
                                             "--no-upnp", "--max-players=4", "--towns=own", "--start-when=1"], out, headless=True, keep=a.keep)
                client = Instance("client", driver_args("mp_dedicated_client", out / "client", a.res,
                                                        list(a.extra) + [f"port={port}"]), out, prefs=prefs, keep=a.keep)
                instances = [server, client]
                server.start()
                time.sleep(6)
                client.start()
                codes_client = client.wait(a.timeout)
                if server.proc is not None:
                    server.proc.terminate()
                codes = [server.wait(30), codes_client]
                # A terminated server is expected: judge it by its log only.
                codes[0] = 0
                server.lines.append("[QA] RESULT PASS")
            elif a.scenario == "settings":
                # Fresh profile, then a second boot on the same profile.
                first = Instance("settings", driver_args("settings", out, a.res, list(a.extra)), out, keep=True)
                instances = [first]
                first.start()
                codes = [first.wait(a.timeout)]
                second = Instance("settings_verify", driver_args("settings_verify", out, a.res, list(a.extra)), out,
                                  keep=a.keep, data=first.data)
                first.keep = a.keep
                instances.append(second)
                second.start()
                codes.append(second.wait(a.timeout))
            elif a.scenario == "robust":
                inst = Instance("robust", driver_args("robust", out, a.res, list(a.extra)), out, prefs=prefs, keep=a.keep)
                worlds = inst.user_dir / "worlds"
                worlds.mkdir(parents=True, exist_ok=True)
                # Saves of older builds, read-only copies from the real profile.
                real = Path(os.environ.get("APPDATA", str(Path.home()))) / "Godot" / "app_userdata" / "GENESIS" / "worlds"
                olds = sorted(real.glob("*.genesis"), key=lambda p: p.stat().st_mtime) if real.is_dir() else []
                for i, src in enumerate(olds[:1] + olds[-1:] if len(olds) > 1 else olds):
                    shutil.copyfile(src, worlds / f"old_{i}_{src.stem}.genesis")
                instances = [inst]
                inst.start()
                codes = [inst.wait(a.timeout)]
                screens = [] if a.only_main else ["menu", "new_world", "settings", "join", "load", "loading", "game", "pause",
                                                  "register", "dialog"]
                for where in screens:
                    q = Instance(f"quit_{where}", driver_args("robust_quit", out, a.res, list(a.extra) + [f"quit_from={where}"]),
                                 out, prefs=prefs, keep=a.keep)
                    instances.append(q)
                    q.start()
                    codes.append(q.wait(300))
            else:
                inst = Instance(a.scenario, driver_args(a.scenario, out, a.res, list(a.extra)), out,
                                prefs=None if a.scenario == "settings" else prefs, keep=a.keep)
                instances = [inst]
                inst.start()
                codes = [inst.wait(a.timeout)]
        finally:
            for i in instances:
                if i.proc is not None and i.proc.poll() is None:
                    i.proc.kill()
    rc = report(instances, codes)
    for i in instances:
        i.cleanup()
    return rc


if __name__ == "__main__":
    sys.exit(main())
