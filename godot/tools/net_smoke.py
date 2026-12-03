#!/usr/bin/env python3
"""Multi-process network smoke test for GENESIS (docs/specs/networking.md §11).

Starts a headless host and several headless clients on localhost:
  1. a client with a wrong protocol version must be rejected,
  2. a client joins, gets the world, sends a command and matches checksums,
  3. a second client joins mid-game while the first is still in,
  4. a client drops its connection and reconnects with its token,
then tells the host to stop; the host checks it saw every player and that the
reconnect kept the player id.
  5. a dedicated server started from the real server flags takes a client that
     joins, matches checksums, drops and reconnects as the same player.
  6. (--real) a host whose new co-op world waits for players: the client gets
     its own town while nothing ticks, the host presses Start, then pauses; the
     client sees "paused by" the host and its speed request is refused.

Usage:
  python godot/tools/net_smoke.py [--godot PATH] [--port N] [--real]
--real runs every process with the real Game and simulation (generated world,
people walking, blueprints planned with the simulation's own spot finder).
The Godot binary comes from --godot, $GODOT, or the default download path.
Run `godot --headless --path godot --import` once before.
Exit code 0 when every process passed.
"""
from __future__ import annotations

import argparse
import os
import subprocess
import sys
import tempfile
import threading
import time
from pathlib import Path

PROJECT = Path(__file__).resolve().parent.parent
DEFAULT_GODOT = Path.home() / "Downloads" / "Godot_v4.7.2-stable_win64.exe" / "Godot_v4.7.2-stable_win64_console.exe"


def find_godot(arg: str | None) -> str:
    for cand in (arg, os.environ.get("GODOT"), str(DEFAULT_GODOT), "godot"):
        if cand and (Path(cand).exists() or cand == "godot"):
            return cand
    return "godot"


class Proc:
    def __init__(self, godot: str, role: str, extra: list[str]):
        self.role = role
        self.lines: list[str] = []
        cmd = [godot, "--headless", "--path", str(PROJECT), "-s", "res://tools/net_smoke.gd", "--", role, *extra]
        self.p = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
                                  encoding="utf-8", errors="replace")
        self.t = threading.Thread(target=self._read, daemon=True)
        self.t.start()

    def _read(self) -> None:
        assert self.p.stdout is not None
        for line in self.p.stdout:
            line = line.rstrip()
            self.lines.append(line)
            if "[smoke" in line or "[Net]" in line or "ERROR" in line or "SCRIPT" in line:
                print(f"  {self.role:16} | {line}", flush=True)

    def wait(self, timeout: float) -> int:
        try:
            return self.p.wait(timeout=timeout)
        except subprocess.TimeoutExpired:
            self.p.kill()
            self.p.wait()
            return 124

    def engine_errors(self) -> list[str]:
        return [ln for ln in self.lines if ln.startswith("ERROR") or ln.startswith("SCRIPT ERROR")]


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--godot")
    ap.add_argument("--port", type=int, default=24913)
    ap.add_argument("--real", action="store_true", help="use the real Game and simulation")
    args = ap.parse_args()
    godot = find_godot(args.godot)
    real = ["--real"] if args.real else []
    port = [f"--port={args.port}"] + real
    stop = Path(tempfile.gettempdir()) / f"genesis_net_smoke_{os.getpid()}.stop"
    stop.unlink(missing_ok=True)
    results: dict[str, int] = {}
    errors: dict[str, list[str]] = {}

    print(f"net_smoke: {godot} on UDP {args.port}{' with the real simulation' if args.real else ''}")
    host = Proc(godot, "host", port + [f"--stop-file={stop}", "--player-key=" + "1" * 32])
    try:
        time.sleep(2.0)
        bad = Proc(godot, "join-badversion", port + ["--player-key=" + "9" * 32])
        results["join-badversion"] = bad.wait(60)
        errors["join-badversion"] = bad.engine_errors()

        first = Proc(godot, "join", port + ["--player-key=" + "2" * 32])
        time.sleep(4.0)   # the first client is in and the world keeps running
        late = Proc(godot, "join-late", port + ["--player-key=" + "3" * 32])
        results["join"] = first.wait(90)
        results["join-late"] = late.wait(90)
        errors["join"] = first.engine_errors()
        errors["join-late"] = late.engine_errors()

        rc = Proc(godot, "join-reconnect", port + ["--player-key=" + "4" * 32])
        results["join-reconnect"] = rc.wait(120)
        errors["join-reconnect"] = rc.engine_errors()
    finally:
        stop.write_text("stop")
        results["host"] = host.wait(30)
        errors["host"] = host.engine_errors()
        stop.unlink(missing_ok=True)

    # Dedicated server: no local player, so the first client is player 1.
    sport = [f"--port={args.port + 2}"] + real
    server = Proc(godot, "server", sport + [f"--stop-file={stop}", "--server", "--name=Smoke Server",
                                            "--mode=coop", "--no-upnp", "--no-lan", "--expect=1",
                                            "--returning=1", "--world=net_smoke", "--player-key=" + "5" * 32])
    try:
        time.sleep(2.0)
        sc = Proc(godot, "join-reconnect", sport + ["--player-key=" + "6" * 32])
        sc.role = "server-client"
        results["server-client"] = sc.wait(120)
        errors["server-client"] = sc.engine_errors()
    finally:
        stop.write_text("stop")
        results["server"] = server.wait(30)
        errors["server"] = server.engine_errors()
        stop.unlink(missing_ok=True)

    if args.real:
        # Waiting for players, Start and host pause (own town per player).
        wport = [f"--port={args.port + 4}"] + real
        whost = Proc(godot, "host-wait", wport + [f"--stop-file={stop}", "--expect=2", "--returning=0",
                                                  "--player-key=" + "7" * 32])
        try:
            time.sleep(2.0)
            wc = Proc(godot, "join-wait", wport + ["--player-key=" + "8" * 32])
            results["join-wait"] = wc.wait(120)
            errors["join-wait"] = wc.engine_errors()
        finally:
            stop.write_text("stop")
            results["host-wait"] = whost.wait(30)
            errors["host-wait"] = whost.engine_errors()
            stop.unlink(missing_ok=True)

    ok = True
    print("\nnet_smoke results:")
    for role, code in results.items():
        errs = errors.get(role, [])
        passed = code == 0 and not errs
        ok = ok and passed
        print(f"  {role:16} exit {code}{'' if not errs else f', engine errors: {errs[:3]}'} -> {'ok' if passed else 'FAIL'}")
    print("net_smoke:", "PASSED" if ok else "FAILED")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
