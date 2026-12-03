# Release notes

## GENESIS 2 (Godot) 0.2.0 — DRAFT

> **Draft.** Not tagged or released yet. Streams (3D view, HUD, assets) are still being integrated; this section is completed with the evidence of the actual release build before the tag is pushed.

GENESIS 2 is the Godot 4.7 rewrite as a settlement builder with a life-sim heart ([ADR 0007](decisions/0007-godot-city-builder.md), [plan](../plans/CITY_BUILDER_PLAN.md)). Player guide: [`godot/README.md`](../godot/README.md).

### What's in it

- Deterministic, command-driven simulation: people, households, needs, construction and hauling, social life, migration, several towns, economy with coverage, coins and traders, faith, powers, petitions, goals and tiers, difficulty and scenarios.
- Multiplayer: solo, Co-op valley and Rival gods; listen host with UPnP and LAN discovery, join by address, passwords, join any time with snapshot + deltas + checksums, reconnect tokens, persistent player identities, dedicated server.
- Optional local AI (Ollama or OpenAI-compatible, host only) through one bounded scheduler with player-first admission and deterministic fallbacks.
- Original synthesised music, ambience and sound effects; parchment-and-wood menu shell with settings, load/save, lobby.
- Release pipeline: export presets for Windows, Linux and dedicated servers, an app icon, packaged zips with the player guide, license and credits, plus the bare Windows exe.
- **How this release is made:** public downloads are built on the maintainer's PC with `godot/tools/release/release_local.py` ([`godot/docs/specs/release.md`](../godot/docs/specs/release.md)) so that the licensed music (INeedMusic.co "Medieval Music"), footsteps (TomWinandySFX) and, once added, character packs (Superhive) are embedded in the game data under their licenses. They are never committed or uploaded as files. Builds from the repository (CI, the manual "Release (fallback assets, artifacts only)" workflow, self-builders) use the game's own fallback assets.

### Local release dry run (2026-12-03, `release_local.py --version v0.2.0-dryrun --no-upload --allow-missing`)

Windows 11, Godot 4.7.2 official, commit on `godot/release` after merging `feat/godot-foundation` (not tagged; nothing uploaded). 5.8 min end to end once the packs were imported.

| Step | Result |
|---|---|
| Licensed packs | music: imported by `import_licensed_music.py` (16 files, 83.0 MB) and embedded; footsteps: imported by `import_licensed_sfx.py` (450 files, 3.6 MB) and embedded; characters: **missing** (no pack on this PC yet), so `--allow-missing` and the kit villagers. Without `--allow-missing` the script stopped as intended |
| Headless tests | **583 passed, 0 failed** |
| Export Windows Desktop | `GENESIS.exe` **352.3 MB** (single file; 243 MB game data incl. the licensed music and footsteps; checked that all 16 tracks and 450 steps are in the PCK) |
| Export Linux | 316.7 MB |
| Export servers | Windows 111.6 MB (+ console exe), Linux 75.9 MB (no audio, visuals stripped) |
| Upload set | `GENESIS-0.2.0-dryrun-windows.exe` 352.3 MB, `-windows.zip` 274.1 MB, `-linux.zip` 264.6 MB, `GENESIS-Server-…-windows.zip` 40.1 MB, `-linux.zip` 30.5 MB, `SHA256SUMS.txt`; zips checked: no loose licensed or audio/model file |
| Smoke, packaged Windows game | headless boot, exit 0, no script errors; Godot's shutdown leak report (RIDs, ObjectDB) appears after `--quit-after` and is listed as a warning (same when run from the editor) |
| Smoke, packaged Windows server | a real client joined, matched checksums, dropped and reconnected as the same player |
| Version stamp | `project.godot` / `export_presets.cfg` restored afterwards |

### Earlier pipeline evidence (2026-12-03, before the asset and view integration)

| Check | Result |
|---|---|
| Headless Godot tests (`run_tests.gd`) | **459 passed, 0 failed** (about 3 min) |
| Export "Windows Desktop" (single exe, embedded PCK) | `GENESIS.exe` 125.9 MB (109.3 MB engine + 16.6 MB game data) |
| Export "Linux" | `GENESIS.x86_64` 90.3 MB |
| Export "Windows Server" (visuals stripped, audio removed) | `GENESISServer.exe` 110.8 MB + `GENESISServer.console.exe` 0.1 MB (1.5 MB game data) |
| Export "Linux Server" | `GENESISServer.x86_64` 75.1 MB |
| Zips (`package.py`) | Windows 53.7 MB, Linux 44.1 MB, Server Windows 39.5 MB, Server Linux 29.8 MB |
| `smoke_export.py`, Windows game exe | headless boot 300 frames, exit 0, no errors; the exe as dedicated server created a world from the shipped data, a client (editor, `net_smoke.gd --real`) joined, matched checksums, dropped and reconnected as the same player |
| `smoke_export.py`, Windows server build | same LAN test against `GENESISServer.console.exe`: passed |
| Linux game export under WSL (Ubuntu) | headless boot exit 0 |
| Linux server zip under WSL | unzipped with exec bits, `start_server.sh` started the server, world created, log lines flushed (`override.cfg`) |
| `start_server.bat` | starts the Windows server with the defaults from the script |

Not verified yet: the GitHub upload step of `release_local.py` (needs `GH_TOKEN` of the repository owner and a pushed tag); the GitHub Actions export-smoke job and the manual fallback workflow have not run; the Linux LAN client test runs only in CI; no GPU frame-time benchmark of the exported game; no test on other GPUs, older Windows versions or other Linux distributions; the windowed (non-headless) export was not played through by hand in this pass.

### Known limits

- Windows builds are not code-signed: SmartScreen shows a warning on first start (see the player guide).
- Generated art uses the Flux 3 Klein model; its license must be checked before any commercial use.
- No macOS build yet.
- Players behind carrier-grade NAT cannot host for internet friends without a public IP or a dedicated server; there is no relay.

---

## GENESIS classic 0.1.0 — release evidence

**Date:** 2026-12-02 · **Commit:** see the tagged release · **Status:** playable vertical slice

This document records what was actually run while preparing the first release. It is not a promise that every provider, GPU or OS combination works. Unverified paths are named.

### Verified environment

| | |
|---|---|
| OS | Windows 11 Pro 10.0.26200 |
| Node / npm | 22.23.1 / 10.9.8 |
| Browser tests | Playwright 1.65.2, Chromium headless, software rendering (SwiftShader) |
| Simulation | Same TypeScript engine used by server, browser and CLI |
| Ollama | 0.40.19, same machine and a trusted LAN host (96 GB VRAM class) |
| Models | `qwen3.8:27b-mtp-q4_K_M` (remote and default), `qwen3.5:4b-q4_K_M` (same-machine smoke) |
| Docker | Docker 29.9.2 CLI present; **daemon unavailable**, image not built locally |

### Commands and results

| Command | Result |
|---|---|
| `npm run lint` | Pass |
| `npm audit --omit=dev --audit-level=high` | **0 vulnerabilities** (Zod upgraded to 4.6.7 for GHSA-mrhx-c7xc-m3w5) |
| `npm run typecheck` | Pass |
| `npm test` | **39 passed** in 3 files (~4.6 s) |
| `npm run build` | Pass; main minified chunk ~6.49 MB (~1.46 MB gzip), Vite size warning only |
| `npm run test:e2e` | **10 passed** (~2.4 min), headless Chromium software rendering |
| `npm run benchmark -- --seeds 10 --days 30` | 27.0 s; **0 invariant failures** |
| `npm run sim -- --days 30 --seed 42` | 6.48 s; **0 invariants**; hash `9920e9cb070e8e14` |

#### Benchmark aggregate (10 seeds × 30 days, `new-beginnings`, 30 people)

```
population 30.0   health 99.34   hunger 87.07   happiness 95.22
food 21775.7      marketFood 533.1   money 12034.6
belief 42.6       fear 2.69      open prayers 0.9
invariant failures: none
```

The food total includes private inventories; the market stock is the separate `marketFood` figure. These are CPU headless numbers, not frame rates.

#### Browser tests (all passed)

Village load and time advance; selecting a villager and reading their reasoning; rain changing weather with visible feedback; god console preview and confirmation; settings; divine-hand move; valley oracle → console; private thought; chronicle from public events; causal chronicle detail.

Screenshots were captured from the real browser build at 1600×1000:

- `docs/screenshots/01-village-day.png`
- `docs/screenshots/02-inspector.png`
- `docs/screenshots/03-rain.png`
- `docs/screenshots/04-night.png`
- `docs/screenshots/05-fire.png`
- `docs/screenshots/06-ai-settings.png`

The browser tests run on software rendering; the reported 5 fps in this environment is **not** representative of a GPU.

### Live local AI verification

All requests passed through the single scheduler with the `remoteBalanced` profile (one in-flight, 30 starts/hour, 100k tokens/hour, 20% duty, 60 s minimum interval).

| Path | Result |
|---|---|
| `POST /api/ai/test` (LAN Ollama) | Healthy, 35 ms, 17 models listed |
| `POST /api/ai/nl` — “the harvest is failing, bring rain but do not hurt anyone” | `source: ai`; validated `setWeather rain` proposal; ~9.2 s cold, ~3.3 s warm |
| `POST /api/ai/oracle` | `source: ai`; three grounded, named suggestions with risk levels, naturalized for the console (~13.5 s) |
| `POST /api/ai/inner-voice` | `source: ai`; one private, grounded thought in ~3.4 s |
| `POST /api/ai/chronicle` | `source: ai`; chronicle from public events with evidence IDs, ~4.5 s |
| Same-machine Ollama, `qwen3.5:4b-q4_K_M` | `source: ai` after switching to structured JSON output; correctly refused an ambiguous “sickest villager” target rather than guessing |
| llama.cpp / OpenAI-compatible | Adapter protocol **unit test passes** (`/v1/models`, `/v1/chat/completions`, usage parsing). The supplied LAN port `1234` was closed during testing; no live llama.cpp run is claimed. |

Structured outputs (`format` JSON schema for Ollama) plus Zod revalidation are used for NL intents, strategy, oracle, chronicle and inner voice. Invalid or empty responses fall back to deterministic in-world text; the UI never presents a fake model answer.

The remote host’s address is intentionally omitted from this report. Configure it in Settings → Local AI or `.env`.

### Security checks exercised

- Remote-mode auth: unauthenticated `/api/state` → 401; correct bearer token → 200; health remains public.
- Command batches are atomic; invalid drops, out-of-bounds edits and unknown targets leave state untouched (unit tests).
- Save-name traversal rejected; save round-trip verified; schema validation on load.
- No secrets returned by `/api/config` or `/api/state`; CSP and security headers asserted in server tests.
- The AI never executes tools; model output is validated, previewed and confirmed.

### Known gaps at this release

- P1/P2 design scope is not implemented (politics, factions, rumors, births/deaths, seasons, multiple settlements, terraforming, modding, creature).
- No representative GPU performance measurement; no claim of 60 fps on any hardware.
- No 365-day endurance run; evidence covers 10-day invariant tests and 30-day runs.
- The Docker image was not built because the local Docker daemon was unavailable. The Dockerfile and Compose configuration are otherwise ready for CI/release.
- GitHub Actions workflows are prepared in the local `ci-workflows` branch. At release preparation the local GitHub token lacked the `workflow` scope, so they were not pushed and have not run. After `gh auth refresh -h github.com -s workflow`, run `git push origin ci-workflows:main`; status must then be read from the Actions tab.
- The llama.cpp live endpoint was unavailable; only its protocol adapter is tested.
- No paid cloud provider is used or configured.
