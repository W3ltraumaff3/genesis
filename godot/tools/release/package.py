#!/usr/bin/env python3
"""Packages exported GENESIS builds into player-ready zips.

  python godot/tools/release/package.py --version 0.2.0 [--build build] [--out dist] [--allow-missing]

Expects the exports at (paths relative to the repository root):
  build/windows/GENESIS.exe                     preset "Windows Desktop"
  build/linux/GENESIS.x86_64                    preset "Linux"
  build/server-windows/GENESISServer.exe        preset "Windows Server" (+ GENESISServer.console.exe)
  build/server-linux/GENESISServer.x86_64       preset "Linux Server"
and writes
  dist/GENESIS-<version>-windows.zip, dist/GENESIS-<version>-linux.zip,
  dist/GENESIS-Server-<version>-windows.zip, dist/GENESIS-Server-<version>-linux.zip,
  dist/SHA256SUMS.txt
Each zip holds one folder with the binary, README.md (godot/README.md),
LICENSE.txt, CREDITS.md and licenses/ (Godot, fonts, per-folder asset credits).
Server zips add start_server.(bat|sh) and override.cfg (flushes log lines).
--bare-exe also copies the Windows game as GENESIS-<version>-windows.exe (one
file, data embedded) for players who just want to download and double-click.
The staged folders stay in dist/stage/ so the smoke test can run the binaries
exactly as players get them.
"""
from __future__ import annotations

import argparse
import hashlib
import shutil
import stat
import sys
import zipfile
from pathlib import Path

GODOT = Path(__file__).resolve().parents[2]
REPO = GODOT.parent
RELEASE = GODOT / "tools" / "release"

# name, build folder, files to copy from it (first one is required), extras from tools/release/server
PACKAGES = [
    ("GENESIS-{v}-windows", "windows", ["GENESIS.exe"], []),
    ("GENESIS-{v}-linux", "linux", ["GENESIS.x86_64"], []),
    ("GENESIS-Server-{v}-windows", "server-windows", ["GENESISServer.exe", "GENESISServer.console.exe"],
     ["start_server.bat", "override.cfg"]),
    ("GENESIS-Server-{v}-linux", "server-linux", ["GENESISServer.x86_64"], ["start_server.sh", "override.cfg"]),
]
EXECUTABLE_SUFFIXES = (".x86_64", ".sh")


def common_files(dest: Path) -> None:
    shutil.copy2(GODOT / "README.md", dest / "README.md")
    shutil.copy2(REPO / "LICENSE", dest / "LICENSE.txt")
    shutil.copy2(RELEASE / "CREDITS.md", dest / "CREDITS.md")
    lic = dest / "licenses"
    lic.mkdir()
    for f in sorted((RELEASE / "licenses").glob("*.txt")):
        shutil.copy2(f, lic / f.name)
    for f in sorted((GODOT / "src" / "ui" / "theme" / "fonts").glob("OFL-*.txt")):
        shutil.copy2(f, lic / f.name)
    # Per-folder asset credits (assets/CREDITS.md, assets/audio/CREDITS.md, ...).
    # Nothing from a licensed (purchased, git-ignored) folder is ever copied.
    for f in sorted((GODOT / "assets").rglob("CREDITS.md")):
        rel = f.parent.relative_to(GODOT / "assets")
        if "licensed" in rel.parts:
            continue
        tag = "-".join(rel.parts) if rel.parts else "assets"
        shutil.copy2(f, lic / f"CREDITS-{tag}.md")


def stage(name: str, src: Path, files: list[str], extras: list[str], stage_root: Path) -> Path | None:
    if not (src / files[0]).is_file():
        return None
    dest = stage_root / name
    if dest.exists():
        shutil.rmtree(dest)
    dest.mkdir(parents=True)
    for f in files:
        if (src / f).is_file():
            shutil.copy2(src / f, dest / f)
    for f in extras:
        data = (RELEASE / "server" / f).read_bytes()
        if f.endswith(".bat"):
            data = data.replace(b"\r\n", b"\n").replace(b"\n", b"\r\n")   # cmd.exe wants CRLF
        (dest / f).write_bytes(data)
    common_files(dest)
    for p in dest.iterdir():
        if p.name.endswith(EXECUTABLE_SUFFIXES):
            p.chmod(p.stat().st_mode | stat.S_IXUSR | stat.S_IXGRP | stat.S_IXOTH)
    return dest


def zip_dir(folder: Path, out: Path) -> None:
    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as z:
        for p in sorted(folder.rglob("*")):
            arc = Path(folder.name) / p.relative_to(folder)
            if p.is_dir():
                continue
            info = zipfile.ZipInfo.from_file(p, arc.as_posix())
            mode = 0o755 if p.name.endswith(EXECUTABLE_SUFFIXES) else 0o644
            info.external_attr = (stat.S_IFREG | mode) << 16
            info.create_system = 3   # unix, so unzip restores the exec bit
            info.compress_type = zipfile.ZIP_DEFLATED
            with p.open("rb") as fh:
                z.writestr(info, fh.read(), compresslevel=9)


def sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as fh:
        for chunk in iter(lambda: fh.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--version", required=True, help="e.g. 0.2.0 or v0.2.0 or dev-abc1234")
    ap.add_argument("--build", default=str(REPO / "build"))
    ap.add_argument("--out", default=str(REPO / "dist"))
    ap.add_argument("--allow-missing", action="store_true", help="skip builds that were not exported")
    ap.add_argument("--bare-exe", action="store_true", help="also ship the Windows exe on its own")
    args = ap.parse_args()
    version = args.version.removeprefix("v")
    build, out = Path(args.build).resolve(), Path(args.out).resolve()
    stage_root = out / "stage"
    stage_root.mkdir(parents=True, exist_ok=True)

    made: list[Path] = []
    for pattern, folder, files, extras in PACKAGES:
        name = pattern.format(v=version)
        staged = stage(name, build / folder, files, extras, stage_root)
        if staged is None:
            if args.allow_missing:
                print(f"package: skip {name} (no {build / folder / files[0]})")
                continue
            print(f"package: missing export {build / folder / files[0]}", file=sys.stderr)
            return 1
        target = out / f"{name}.zip"
        zip_dir(staged, target)
        made.append(target)
        print(f"package: {target.name} {target.stat().st_size / 1e6:.1f} MB")

    if not made:
        print("package: nothing to package", file=sys.stderr)
        return 1
    if args.bare_exe:
        exe = build / "windows" / "GENESIS.exe"
        if not exe.is_file():
            print(f"package: --bare-exe needs {exe}", file=sys.stderr)
            return 1
        target = out / f"GENESIS-{version}-windows.exe"
        shutil.copy2(exe, target)
        made.append(target)
        print(f"package: {target.name} {target.stat().st_size / 1e6:.1f} MB")
    sums = out / "SHA256SUMS.txt"
    sums.write_text("".join(f"{sha256(p)}  {p.name}\n" for p in made), encoding="utf-8")
    print(f"package: {sums.name}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
