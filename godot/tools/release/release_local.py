#!/usr/bin/env python3
"""Builds a public GENESIS release on the maintainer's PC and uploads it to GitHub.

Public releases are built locally (docs/specs/release.md) because purchased
assets (licensed music, footsteps, character packs) live only on the
maintainer's machine, in git-ignored folders. They end up inside the exported
game data, never as loose files. CI builds the same presets with the game's
own fallback assets only.

  python godot/tools/release/release_local.py --version v0.2.0
  python godot/tools/release/release_local.py --version v0.2.0-dryrun --no-upload

Steps:
  1. git: clean working tree; for an upload the commit must carry the version
     tag (pushed to GitHub) or be the tip of main.
  2. licensed packs: every godot/tools/*/import_licensed_*.py whose output
     folder is missing or empty is run; then every pack is listed as present or
     missing. Missing packs stop the release unless --allow-missing.
  3. import + full headless test suite.
  4. stamp the version (set_version.py; restored afterwards).
  5. export all presets: Windows (one exe, data embedded), Linux, both servers.
  6. package.py: zips + bare GENESIS-<v>-windows.exe + SHA256SUMS.txt in dist/<v>/.
  7. smoke_export.py on the packaged Windows game and Windows server.
  8. upload (unless --no-upload): gh release create (draft, generated notes) or,
     if the release exists, gh release upload --clobber.

Auth for the upload: GH_TOKEN must be set to a token of the account that owns
the repository. The maintainer runs, without switching the global gh account:
  GH_TOKEN=$(gh auth token -u W3ltraumaff3) python godot/tools/release/release_local.py --version v0.2.0
(PowerShell: $env:GH_TOKEN = gh auth token -u W3ltraumaff3; python ...)

Options:
  --draft / --no-draft   create the release as a draft (default) or publish it at once
  --no-upload            build, test and package only (dry run)
  --allow-missing        go on without some licensed packs (the build falls back to the
                         game's own assets for them)
  --allow-dirty          allow uncommitted changes (never for a real release)
  --godot PATH           Godot 4.7.2 editor binary (default: $GODOT or the usual download path)
  --repo OWNER/NAME      GitHub repository (default: from the origin remote)
"""
from __future__ import annotations

import argparse
import os
import re
import shutil
import subprocess
import sys
import time
import zipfile
from pathlib import Path

GODOT = Path(__file__).resolve().parents[2]
REPO = GODOT.parent
RELEASE = GODOT / "tools" / "release"
DEFAULT_GODOT = Path.home() / "Downloads" / "Godot_v4.7.2-stable_win64.exe" / "Godot_v4.7.2-stable_win64_console.exe"
VERSION_RE = re.compile(r"^v\d+\.\d+\.\d+(-[0-9A-Za-z.\-]+)?$")
# Licensed packs that live outside an import tool (dropped in by hand), relative to godot/.
MANUAL_PACKS = {"characters": "assets/licensed/characters"}
# Where licensed files may live (git-ignored), relative to godot/.
LICENSED_ROOTS = ["assets/audio/licensed", "assets/licensed"]
PRESETS = [
    ("Windows Desktop", "windows/GENESIS.exe"),
    ("Linux", "linux/GENESIS.x86_64"),
    ("Windows Server", "server-windows/GENESISServer.exe"),
    ("Linux Server", "server-linux/GENESISServer.x86_64"),
]


class ReleaseError(Exception):
    pass


def step(text: str) -> None:
    print(f"\n=== {text}", flush=True)


def run(cmd: list[str], cwd: Path = REPO, check: bool = True, env: dict | None = None) -> subprocess.CompletedProcess:
    print("  $ " + " ".join(cmd), flush=True)
    res = subprocess.run(cmd, cwd=cwd, env=env)
    if check and res.returncode != 0:
        raise ReleaseError(f"command failed ({res.returncode}): {' '.join(cmd)}")
    return res


def out(cmd: list[str], cwd: Path = REPO, env: dict | None = None) -> str:
    res = subprocess.run(cmd, cwd=cwd, capture_output=True, text=True, env=env)
    return res.stdout.strip() if res.returncode == 0 else ""


def find_godot(arg: str | None) -> str:
    for cand in (arg, os.environ.get("GODOT"), str(DEFAULT_GODOT)):
        if cand and Path(cand).exists():
            return cand
    raise ReleaseError("Godot 4.7.2 not found: pass --godot PATH or set GODOT")


# --- 1. git ---------------------------------------------------------------

def is_import_byproduct(path: str) -> bool:
    """Untracked files Godot's import creates by itself: *.import / *.uid sidecars
    and textures it extracts from model files (assets/models/**.png)."""
    if path.endswith((".import", ".uid")):
        return True
    return path.startswith("godot/assets/models/") and path.endswith(".png")


def check_git(version: str, upload: bool, allow_dirty: bool) -> str:
    step("git")
    lines = out(["git", "status", "--porcelain"]).splitlines()
    generated = [ln for ln in lines if ln.startswith("?? ") and is_import_byproduct(ln[3:].strip().strip('"'))]
    dirty = "\n".join(ln for ln in lines if ln not in generated)
    if generated:
        print(f"  note: {len(generated)} untracked files that Godot's import generates (.import, .uid, textures "
              f"extracted from models) are ignored; their stream should commit or git-ignore them")
    if dirty:
        msg = "the working tree has uncommitted or untracked changes:\n" + dirty
        if not allow_dirty:
            raise ReleaseError(msg + "\ncommit or stash them (or --allow-dirty for a test build)")
        print("  WARNING: " + msg)
    head = out(["git", "rev-parse", "HEAD"])
    tags = out(["git", "tag", "--points-at", "HEAD"]).split()
    main_tips = {out(["git", "rev-parse", ref]) for ref in ("main", "origin/main")} - {""}
    print(f"  HEAD {head[:12]}, tags here: {', '.join(tags) or '-'}, main tip: {'yes' if head in main_tips else 'no'}")
    if version in tags:
        if upload and not out(["git", "ls-remote", "--tags", "origin", f"refs/tags/{version}"]):
            raise ReleaseError(f"tag {version} is not on GitHub yet: git push origin {version}")
    elif head in main_tips:
        if upload:
            raise ReleaseError(f"HEAD is the tip of main but has no tag {version}: "
                               f"git tag -a {version} -m \"GENESIS {version}\" && git push origin {version}")
    elif upload:
        raise ReleaseError(f"HEAD is neither tagged {version} nor the tip of main")
    else:
        print(f"  WARNING: HEAD is neither tagged {version} nor the tip of main (fine for --no-upload)")
    return head


# --- 2. licensed packs ----------------------------------------------------

def pack_files(folder: Path) -> list[Path]:
    if not folder.is_dir():
        return []
    return [p for p in folder.rglob("*") if p.is_file() and not p.name.endswith(".import")
            and p.name not in (".gitignore", "README.md", ".gdignore")]


def import_tools() -> dict[str, tuple[Path, Path]]:
    """name -> (tool, output folder). The output folder is the one the tool's
    docstring names as `<godot>/assets/.../licensed/<pack>/` (the convention every
    import_licensed_*.py follows)."""
    tools: dict[str, tuple[Path, Path]] = {}
    for tool in sorted(GODOT.glob("tools/*/import_licensed_*.py")):
        m = re.search(r"<godot>/(assets/(?:[\w-]+/)*licensed/[\w-]+)/", tool.read_text(encoding="utf-8"))
        if not m:
            print(f"  WARNING: {tool.relative_to(REPO)} names no <godot>/assets/.../licensed/<pack>/ folder; skipped")
            continue
        name = tool.stem.removeprefix("import_licensed_")
        tools[name] = (tool, GODOT / m.group(1))
    return tools


def check_licensed(allow_missing: bool) -> dict[str, dict]:
    step("licensed packs")
    packs: dict[str, dict] = {}
    for name, (tool, folder) in import_tools().items():
        if not pack_files(folder):
            print(f"  {name}: {folder.relative_to(GODOT)} is empty, running {tool.relative_to(REPO)}")
            res = run([sys.executable, str(tool)], check=False)
            if res.returncode != 0:
                print(f"  WARNING: {tool.name} failed ({res.returncode}); is the purchased pack on this PC?")
        packs[name] = {"folder": folder}
    for name, rel in MANUAL_PACKS.items():
        packs.setdefault(name, {"folder": GODOT / rel})
    # Anything else someone dropped into a licensed folder is listed too.
    known = {p["folder"].resolve() for p in packs.values()}
    for root in LICENSED_ROOTS:
        r = GODOT / root
        if r.is_dir():
            for d in sorted(p for p in r.iterdir() if p.is_dir()):
                if d.resolve() not in known:
                    packs[d.name] = {"folder": d}
    missing = []
    for name, info in packs.items():
        files = pack_files(info["folder"])
        info["files"] = len(files)
        info["mb"] = sum(f.stat().st_size for f in files) / 1e6
        state = f"present ({len(files)} files, {info['mb']:.1f} MB)" if files else "MISSING"
        print(f"  {name:12} {info['folder'].relative_to(GODOT)}: {state}")
        if not files:
            missing.append(name)
    if missing:
        msg = f"licensed packs missing: {', '.join(missing)} (the build would use the fallback assets for them)"
        if not allow_missing:
            raise ReleaseError(msg + "\nimport them, or pass --allow-missing")
        print("  WARNING: " + msg)
    return packs


# --- 3-7. build -------------------------------------------------------------

def run_tests(godot: str) -> None:
    step("import and headless tests")
    run([godot, "--headless", "--path", str(GODOT), "--import"])
    run([godot, "--headless", "--path", str(GODOT), "-s", "res://tests/godot/run_tests.gd"])


def export_all(godot: str, build: Path) -> None:
    step("export")
    if build.exists():
        shutil.rmtree(build)
    for preset, rel in PRESETS:
        target = build / rel
        target.parent.mkdir(parents=True, exist_ok=True)
        run([godot, "--headless", "--path", str(GODOT), "--export-release", preset, str(target)])
        if not target.is_file() or target.stat().st_size == 0:
            raise ReleaseError(f"export of '{preset}' produced no {target}")
        print(f"  {preset:16} {target.stat().st_size / 1e6:8.1f} MB  {target}")


def check_dist(dist: Path, version: str) -> list[Path]:
    """The upload list: only our zips, the bare exe and the checksums. No zip may
    hold loose licensed files (they belong inside the exported game data only)."""
    allowed = re.compile(rf"^(GENESIS(-Server)?-{re.escape(version)}-(windows|linux)\.zip"
                         rf"|GENESIS-{re.escape(version)}-windows\.exe|SHA256SUMS\.txt)$")
    assets = sorted(p for p in dist.iterdir() if p.is_file() and allowed.match(p.name))
    for z in (p for p in assets if p.suffix == ".zip"):
        with zipfile.ZipFile(z) as zf:
            for name in zf.namelist():
                parts = name.lower().split("/")
                if "licensed" in parts or name.lower().endswith((".ogg", ".wav", ".mp3", ".glb", ".fbx", ".blend")):
                    raise ReleaseError(f"{z.name} contains a loose asset file: {name}")
    return assets


def notes(tag: str) -> str:
    version = tag.removeprefix("v")
    repo_file = f"https://github.com/{{repo}}/blob/{tag}/godot/README.md"
    return "\n".join([
        "## Download",
        "",
        f"- **Windows:** `GENESIS-{version}-windows.exe` (one file: download and double-click) or "
        f"`GENESIS-{version}-windows.zip` (with the player guide and credits).",
        f"- **Linux:** `GENESIS-{version}-linux.zip` - unzip, run `./GENESIS.x86_64`.",
        f"- **Dedicated server (optional):** `GENESIS-Server-{version}-windows.zip` / `-linux.zip` - run `start_server`.",
        "",
        "Everyone who plays together needs the same version. Hosting, joining, local AI and troubleshooting: "
        f"`README.md` in the zip ([online]({repo_file})). Checksums: `SHA256SUMS.txt`.",
        "",
        "These downloads include licensed music, sound effects and character art inside the game data, "
        "used under their licenses (see `CREDITS.md`). Builds made from the repository use the game's own fallback assets.",
        "",
    ])


def upload(version: str, assets: list[Path], repo: str, draft: bool) -> None:
    step("upload to GitHub")
    if not os.environ.get("GH_TOKEN"):
        raise ReleaseError("GH_TOKEN is not set. Run with the repository owner's token, e.g.\n"
                           "  GH_TOKEN=$(gh auth token -u W3ltraumaff3) python godot/tools/release/release_local.py ...\n"
                           "(this never switches the global gh account)")
    env = dict(os.environ)
    login = out(["gh", "api", "user", "--jq", ".login"], env=env)
    print(f"  uploading to {repo} as {login or '(unknown account)'}")
    files = [str(p) for p in assets]
    exists = subprocess.run(["gh", "release", "view", version, "--repo", repo],
                            capture_output=True, text=True, env=env).returncode == 0
    if exists:
        run(["gh", "release", "upload", version, *files, "--repo", repo, "--clobber"], env=env)
        print(f"  updated the assets of the existing release {version}")
        return
    notes_file = assets[0].parent / "release-notes.md"
    notes_file.write_text(notes(version).replace("{repo}", repo), encoding="utf-8")
    cmd = ["gh", "release", "create", version, *files, "--repo", repo, "--title", f"GENESIS {version}",
           "--notes-file", str(notes_file), "--generate-notes", "--verify-tag"]
    if draft:
        cmd.append("--draft")
    if "-" in version:
        cmd.append("--prerelease")
    run(cmd, env=env)
    print(f"  created {'draft ' if draft else ''}release {version}")


def default_repo() -> str:
    url = out(["git", "remote", "get-url", "origin"])
    m = re.search(r"github\.com[:/]([^/]+/[^/]+?)(?:\.git)?$", url)
    return m.group(1) if m else ""


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--version", required=True, help="tag name, e.g. v0.2.0 or v0.3.0-beta.1")
    ap.add_argument("--draft", dest="draft", action="store_true", default=True)
    ap.add_argument("--no-draft", dest="draft", action="store_false")
    ap.add_argument("--no-upload", action="store_true")
    ap.add_argument("--allow-missing", action="store_true")
    ap.add_argument("--allow-dirty", action="store_true")
    ap.add_argument("--godot")
    ap.add_argument("--repo", default="")
    args = ap.parse_args()
    version = args.version.strip()
    if not VERSION_RE.match(version):
        print(f"release_local: '{version}' is not a tag like v1.2.3 or v1.2.3-beta.1", file=sys.stderr)
        return 2
    upload_wanted = not args.no_upload
    repo = args.repo or default_repo()
    build = REPO / "build" / "release"
    dist = REPO / "dist" / version
    stamped = [GODOT / "project.godot", GODOT / "export_presets.cfg"]
    originals = {p: p.read_bytes() for p in stamped}
    start = time.monotonic()
    try:
        if upload_wanted and not repo:
            raise ReleaseError("cannot tell the GitHub repository from the origin remote: pass --repo OWNER/NAME")
        if upload_wanted and not os.environ.get("GH_TOKEN"):
            raise ReleaseError("GH_TOKEN is not set (see --help); use --no-upload for a dry run")
        godot = find_godot(args.godot)
        check_git(version, upload_wanted, args.allow_dirty)
        packs = check_licensed(args.allow_missing)
        run_tests(godot)
        step(f"stamp version {version}")
        run([sys.executable, str(RELEASE / "set_version.py"), version])
        export_all(godot, build)
        step("package")
        if dist.exists():
            shutil.rmtree(dist)
        run([sys.executable, str(RELEASE / "package.py"), "--version", version, "--build", str(build),
             "--out", str(dist), "--bare-exe"])
        v = version.removeprefix("v")
        step("smoke test (Windows game and server, as packaged)")
        run([sys.executable, str(RELEASE / "smoke_export.py"),
             "--game", str(dist / "stage" / f"GENESIS-{v}-windows" / "GENESIS.exe"),
             "--server-bin", str(dist / "stage" / f"GENESIS-Server-{v}-windows" / "GENESISServer.console.exe"),
             "--godot", godot])
        # package.py names files without the leading "v".
        assets = check_dist(dist, v)
        step("summary")
        for name, info in packs.items():
            print(f"  licensed {name:12} {'embedded' if info['files'] else 'missing (fallback)'}")
        for p in assets:
            print(f"  {p.name:45} {p.stat().st_size / 1e6:8.1f} MB")
        if upload_wanted:
            upload(version, assets, repo, args.draft)
        else:
            print(f"  --no-upload: nothing was uploaded. The files are in {dist}")
    except ReleaseError as e:
        print(f"\nrelease_local: FAILED: {e}", file=sys.stderr)
        return 1
    finally:
        for p, data in originals.items():
            if p.read_bytes() != data:
                p.write_bytes(data)
    print(f"\nrelease_local: done in {(time.monotonic() - start) / 60:.1f} min")
    return 0


if __name__ == "__main__":
    sys.exit(main())
