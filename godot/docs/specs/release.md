# Spec: Releases

**Status:** implemented · **Owner:** stream RELEASE · Files: `export_presets.cfg`, `tools/release/**`, `.github/workflows/release.yml`, `.github/actions/setup-godot-templates/`, `README.md` (player guide)

## 1. Two kinds of builds

| | Public release | Repository build |
|---|---|---|
| Made by | the maintainer, on their PC: `tools/release/release_local.py` | anyone: CI, `release.yml` (manual), or a self-builder exporting from a checkout |
| Assets | game assets **plus the licensed packs** (music, footsteps, characters) embedded in the exported game data | game assets only; every licensed pack falls back to the game's own asset (original score, synthesised steps, kit characters) |
| Where it goes | a GitHub Release (draft by default; the maintainer publishes it) | workflow artifact / local folder; never a GitHub Release |

Product owner decision (2026-12-03): purchased assets may ship **inside** the game's exported data (the PCK embedded in the executables) but are never committed, uploaded or attached as files. Their folders are git-ignored: `assets/audio/licensed/**` (INeedMusic.co "Medieval Music", TomWinandySFX footsteps) and `assets/licensed/**` (purchased character and animal packs). See `audio.md` §4.1 and §5.4 for the audio packs.

## 2. Presets (`export_presets.cfg`)

| Preset | Output | Notes |
|---|---|---|
| Windows Desktop | `GENESIS.exe` | one file, PCK embedded, icon and version info |
| Linux | `GENESIS.x86_64` | PCK embedded |
| Windows Server | `GENESISServer.exe` + `.console.exe` | `dedicated_server` export: visuals stripped to placeholders, `assets/audio/` removed (licensed audio too); starts serving without `--server` |
| Linux Server | `GENESISServer.x86_64` | as above |

All presets leave out `tests/`, `tools/`, `docs/`, the dev capture scene, asset previews and captions, and include `src/data/*.json`. Licensed folders are **not** excluded: an export embeds whatever packs are imported on the machine that builds it.

## 3. Public release (`release_local.py`)

```text
GH_TOKEN=$(gh auth token -u W3ltraumaff3) python godot/tools/release/release_local.py --version v0.2.0
python godot/tools/release/release_local.py --version v0.2.0-rc1 --no-upload      # dry run
```

PowerShell: `$env:GH_TOKEN = gh auth token -u W3ltraumaff3` first. The token is read from the environment only; the script never switches the global `gh` account.

1. **git:** clean working tree (untracked files count). For an upload the commit must carry the version tag, already pushed (`--verify-tag`); the tip of `main` without the tag stops with the commands to tag and push.
2. **Licensed packs:** every `tools/*/import_licensed_*.py` is found by name; its output folder is the `<godot>/assets/.../licensed/<pack>/` path named in its docstring (convention for new import tools). Empty output folders trigger the tool (default source paths, see each tool). Then every pack (tool outputs, `assets/licensed/characters`, any other folder under the licensed roots) is printed as present (files, MB) or missing. Missing packs stop the release unless `--allow-missing`.
3. Import + the full headless test suite.
4. `set_version.py <tag>` stamps `application/config/version` and the Windows file/product version (restored afterwards; the handshake compares versions, so host and clients need the same release).
5. Export all four presets into `build/release/`.
6. `package.py --bare-exe` into `dist/<version>/`: four zips (binary, `README.md`, `LICENSE.txt`, `CREDITS.md`, `licenses/`; servers add `start_server.*` and `override.cfg`), the bare `GENESIS-<version>-windows.exe`, `SHA256SUMS.txt`. No file from a licensed folder is copied, also no credits file from one.
7. `smoke_export.py` on the packaged Windows game (headless boot) and Windows server (a real client joins, matches checksums, reconnects).
8. The upload list is checked: only the zips, the bare exe and the checksums; no zip may hold a loose audio/model file or a `licensed` path. Then `gh release create <tag> … --generate-notes --draft --verify-tag` (pre-release when the tag has a `-`), or `gh release upload --clobber` if the release exists. `--no-draft` publishes at once.

## 4. Repository builds

- **CI** (`ci.yml`): headless tests and the "Godot export smoke" job (Linux game + server export, boot, LAN join) on every push and PR.
- **`release.yml` — "Release (fallback assets, artifacts only)":** manual only (`workflow_dispatch`); tests, exports all presets, packages (`-fallback` suffix when run on a tag), smoke-tests the Linux builds and uploads a workflow artifact. Tags don't trigger it and it never creates a GitHub Release.
- **Self-builders:** install the 4.7.2 export templates and export from the editor or `godot --headless --path godot --export-release "<preset>" <path>`; the result uses the fallback assets.

## 5. Credits and licenses

`tools/release/CREDITS.md` ships in every zip. It credits the licensed packs as a courtesy even where no attribution is required (INeedMusic.co), names TomWinandySFX and the Superhive creators of the character packs, and keeps the Flux model license note. Font (OFL) and Godot license texts go to `licenses/`.
