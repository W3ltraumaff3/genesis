#!/usr/bin/env python3
"""Smoke test for exported GENESIS builds (local and CI).

Checks, in order:
  boot    the exported game boots headless into the main menu and runs N frames
          (--headless --quit-after N): exit code 0 and no engine/script errors.
  server  the exported binary (game or dedicated server build) starts as a
          dedicated server from the real flags (--server --port ... --no-upnp
          --no-lan), creates a world from the shipped data, and a client (the
          Godot editor running tools/net_smoke.gd from this checkout, same
          protocol and version) joins, matches checksums, drops and reconnects
          as the same player.

Usage:
  python godot/tools/release/smoke_export.py --game build/windows/GENESIS.exe
  python godot/tools/release/smoke_export.py --game build/linux/GENESIS.x86_64 \\
      --server-bin build/server-linux/GENESISServer.x86_64 --godot ~/godot/godot
--game      exported game binary (boot test; also the server test when no --server-bin)
--server-bin exported dedicated-server binary (server test)
--godot     Godot editor binary for the client (default: $GODOT or the usual download path)
--no-server skip the LAN test (boot only)
Run `godot --headless --path godot --import` once before (the client needs it).
Exit code 0 when everything passed.
"""
from __future__ import annotations

import argparse
import os
import subprocess
import sys
import threading
import time
from pathlib import Path

PROJECT = Path(__file__).resolve().parents[2]
DEFAULT_GODOT = Path.home() / "Downloads" / "Godot_v4.7.2-stable_win64.exe" / "Godot_v4.7.2-stable_win64_console.exe"
WORLD = "release_smoke"
# Lines that mark a real problem in a Godot log.
BAD_PREFIXES = ("ERROR:", "SCRIPT ERROR:", "USER ERROR:", "USER SCRIPT ERROR:")


def find_godot(arg: str | None) -> str:
    for cand in (arg, os.environ.get("GODOT"), str(DEFAULT_GODOT)):
        if cand and Path(cand).exists():
            return cand
    return "godot"


# Godot's leak report at shutdown ("... leaked at exit", "... still in use at exit")
# is listed as a warning, not a failure: it says nothing about the game running.
EXIT_LEAK_MARKERS = ("leaked at exit", "still in use at exit")


def bad_lines(lines: list[str]) -> list[str]:
    return [ln for ln in lines if ln.lstrip().startswith(BAD_PREFIXES)
            and not any(m in ln for m in EXIT_LEAK_MARKERS)]


def leak_lines(lines: list[str]) -> list[str]:
    return [ln for ln in lines if any(m in ln for m in EXIT_LEAK_MARKERS)]


class Proc:
    """A child process whose output is collected line by line."""

    def __init__(self, cmd: list[str], tag: str):
        self.tag = tag
        self.lines: list[str] = []
        self.p = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
                                  encoding="utf-8", errors="replace")
        self.t = threading.Thread(target=self._read, daemon=True)
        self.t.start()

    def _read(self) -> None:
        assert self.p.stdout is not None
        for line in self.p.stdout:
            line = line.rstrip()
            self.lines.append(line)
            print(f"  {self.tag:7} | {line}", flush=True)

    def wait_for(self, text: str, timeout: float) -> bool:
        end = time.monotonic() + timeout
        while time.monotonic() < end:
            if any(text in ln for ln in self.lines):
                return True
            if self.p.poll() is not None:
                time.sleep(0.2)
                return any(text in ln for ln in self.lines)
            time.sleep(0.2)
        return False

    def wait(self, timeout: float) -> int:
        try:
            return self.p.wait(timeout=timeout)
        except subprocess.TimeoutExpired:
            self.kill()
            return 124

    def kill(self) -> None:
        if self.p.poll() is None:
            self.p.kill()
            self.p.wait()
        self.t.join(timeout=5)


def boot_test(game: str, frames: int) -> bool:
    print(f"boot: {game} --headless --quit-after {frames}")
    start = time.monotonic()
    proc = Proc([game, "--headless", "--quit-after", str(frames)], "boot")
    code = proc.wait(180)
    proc.t.join(timeout=5)
    errs = bad_lines(proc.lines)
    ok = code == 0 and not errs and any("Godot Engine" in ln for ln in proc.lines)
    print(f"boot: exit {code}, {len(errs)} error lines, {time.monotonic() - start:.1f} s -> {'ok' if ok else 'FAIL'}")
    for e in errs[:10]:
        print(f"  {e}")
    leaks = leak_lines(proc.lines)
    if leaks:
        print(f"boot: WARNING, {len(leaks)} leak reports at shutdown (not counted as failures):")
        for e in leaks:
            print(f"  {e.strip()}")
    return ok


def user_worlds_dirs() -> list[Path]:
    home = Path.home()
    return [
        Path(os.environ.get("APPDATA", home / "AppData" / "Roaming")) / "Godot" / "app_userdata" / "GENESIS" / "worlds",
        Path(os.environ.get("XDG_DATA_HOME", home / ".local" / "share")) / "godot" / "app_userdata" / "GENESIS" / "worlds",
    ]


def remove_smoke_world() -> None:
    for d in user_worlds_dirs():
        for f in d.glob(f"{WORLD}*"):
            f.unlink(missing_ok=True)


def server_test(server_bin: str, godot: str, port: int) -> bool:
    print(f"server: {server_bin} as dedicated server on UDP {port}, client {godot}")
    remove_smoke_world()
    server = Proc([server_bin, "--headless", "--", "--server", f"--port={port}", "--no-upnp", "--no-lan",
                   f"--world={WORLD}", "--name=Release smoke", "--mode=coop"], "server")
    ok = False
    try:
        if not server.wait_for("[Net] Dedicated server", 90):
            print("server: did not report listening")
            return False
        # The world is created right after listening; give it a moment.
        time.sleep(3.0)
        client = Proc([godot, "--headless", "--path", str(PROJECT), "-s", "res://tools/net_smoke.gd", "--",
                       "join-reconnect", "--real", f"--port={port}", "--player-key=" + "6" * 32], "client")
        code = client.wait(150)
        client.t.join(timeout=5)
        server_lines = list(server.lines)
        joins = [ln for ln in server_lines if "[Net]" in ln and "join" in ln.lower()]
        errs = bad_lines(server_lines) + bad_lines(client.lines)
        ok = code == 0 and not errs and len(joins) >= 1
        print(f"server: client exit {code}, server join lines {len(joins)}, {len(errs)} error lines"
              f" -> {'ok' if ok else 'FAIL'}")
        for e in errs[:10]:
            print(f"  {e}")
    finally:
        server.kill()   # errors printed after the kill are shutdown noise, not counted
        remove_smoke_world()
    return ok


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--game", required=True)
    ap.add_argument("--server-bin")
    ap.add_argument("--godot")
    ap.add_argument("--port", type=int, default=24931)
    ap.add_argument("--frames", type=int, default=300)
    ap.add_argument("--no-server", action="store_true")
    args = ap.parse_args()
    args.game = str(Path(args.game).resolve())
    if args.server_bin:
        args.server_bin = str(Path(args.server_bin).resolve())
    results = {"boot": boot_test(args.game, args.frames)}
    if not args.no_server:
        results["server"] = server_test(args.server_bin or args.game, find_godot(args.godot), args.port)
    print("\nsmoke_export results:")
    for name, passed in results.items():
        print(f"  {name:7} {'ok' if passed else 'FAIL'}")
    ok = all(results.values())
    print("smoke_export:", "PASSED" if ok else "FAILED")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
