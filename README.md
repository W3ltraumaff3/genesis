# GENESIS

**Build, they live.** A cozy settlement builder with a life-sim heart: you are the valley's god *and* its town planner. Place cottages, fields and workshops; families arrive, take jobs, fall in love, raise children, quarrel and pray. Play alone, or host a valley for your friends.

[![CI](https://github.com/W3ltraumaff3/genesis/actions/workflows/ci.yml/badge.svg)](https://github.com/W3ltraumaff3/genesis/actions/workflows/ci.yml)
[![CodeQL](https://github.com/W3ltraumaff3/genesis/actions/workflows/codeql.yml/badge.svg)](https://github.com/W3ltraumaff3/genesis/actions/workflows/codeql.yml)
[![OpenSSF Scorecard](https://api.securityscorecards.dev/projects/github.com/W3ltraumaff3/genesis/badge)](https://securityscorecards.dev/viewer/?uri=github.com/W3ltraumaff3/genesis)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)

![GENESIS main menu](godot/docs/screenshots/ui/02_main_menu.jpg)

**[Download](https://github.com/W3ltraumaff3/genesis/releases)** · **[Player guide](godot/README.md)** · **[Specs](godot/docs/specs/README.md)** · **[Plan](plans/CITY_BUILDER_PLAN.md)** · **[Release notes](docs/RELEASE_NOTES.md)**

The repository holds two games:

- **GENESIS 2** (`godot/`, Godot 4.7) is the main game and gets all new work ([ADR 0007](docs/decisions/0007-godot-city-builder.md)).
- **GENESIS classic** (the TypeScript/Babylon.js browser game at the root) stays playable and documented [below](#genesis-classic-typescript) until GENESIS 2 reaches parity, then moves to `legacy/`.

---

## GENESIS 2 (Godot)

### What it is

- **You build, they live.** Place individual buildings as blueprints; villagers haul materials and build them. Every building changes someone's life in a way you can see.
- **Everyone is a person.** Names, families, homes, jobs, needs, moods, relationships and memories, all readable in the village register.
- **Pressure with a way out.** Food, wood, stone and tools; needs, happiness and social life build up visibly before they hurt, with a readable cause and a fix.
- **A god with a budget.** Faith is earned from worship and spent on miracles, faster construction and answered prayers.
- **Several towns per world**, connected by roads, trade and migration, from a two-family **wagon start** up to towns.
- **Play together.** Solo, **Co-op valley** (shared village, own faith per god) or **Rival gods** (compete for believers). One player hosts (UPnP, LAN discovery, join by `IP:port`, password), friends join any time; or run a **dedicated server**.
- **Optional local AI.** With Ollama on the host, villagers answer in their own words, write backstories, petitions and a chronicle. One bounded scheduler, player requests first (ADR 0006), no cloud fallback, built-in texts whenever the model is busy or missing.

### Play

Download the zip for Windows or Linux from **[Releases](https://github.com/W3ltraumaff3/genesis/releases)**, unzip and start `GENESIS.exe` / `GENESIS.x86_64`. Hosting, joining, the dedicated server, local AI, saves and troubleshooting: **[player guide](godot/README.md)**.

### Build from source

Requires **Godot 4.7.2** (standard build, not .NET).

```text
godot --headless --path godot --import                         # once, and after asset changes
godot --path godot                                             # play
godot --headless --path godot -s res://tests/godot/run_tests.gd   # all headless tests
python godot/tools/net_smoke.py --real                         # multi-process network smoke
```

Specs are the source of truth: [`godot/docs/specs/`](godot/docs/specs/README.md) (conventions, stream ownership, data contract; simulation, economy, faith and goals, networking, AI, audio, UI).

```
godot/src/sim        pure, deterministic simulation (RefCounted, seeded RNG, commands only)
godot/src/net        snapshots, deltas, positions, LAN discovery (autoloads Net, Session)
godot/src/ai         bounded AI scheduler and providers (autoload Ai)
godot/src/view       3D valley rendering;   godot/src/ui   shell, HUD, register, theme
godot/src/data       buildings, balance, economy, goals, powers, scenarios (JSON)
godot/assets         generated art, original audio, credits
godot/tests/godot    headless tests;        godot/tools   smoke, balance, asset and release tools
```

### Release builds

`godot/export_presets.cfg` has four presets: **Windows Desktop** (single exe, embedded data), **Linux**, and **Windows Server** / **Linux Server** (dedicated-server export: no graphics or audio data). How releases are made: [`godot/docs/specs/release.md`](godot/docs/specs/release.md).

- **Public releases are built locally** by the maintainer with `python godot/tools/release/release_local.py --version vX.Y.Z`: it checks the git state, imports the purchased asset packs when needed (licensed music, footsteps, characters; git-ignored, never committed or uploaded as files), runs the tests, exports all presets, smoke-tests the Windows builds, packages the zips plus a bare `GENESIS-<version>-windows.exe`, and creates a **draft** GitHub Release. The licensed assets travel only inside the exported game data.
- **Builds from the repository** (yours, CI, or the manual workflow "Release (fallback assets, artifacts only)") contain no purchased assets and use the game's own fallback music, footsteps and characters. To export one yourself, install the 4.7.2 export templates, then `godot --headless --path godot --export-release "Windows Desktop" ../build/windows/GENESIS.exe`, `python godot/tools/release/package.py --version dev --allow-missing` and `python godot/tools/release/smoke_export.py --game build/windows/GENESIS.exe`.
- **CI** runs the headless tests and an export smoke (Linux game and server export, boot, LAN join) on every push and pull request.

### Status

GENESIS 2 is in active development (see [Release notes](docs/RELEASE_NOTES.md), GENESIS 2 section). Simulation, economy, faith and goals, multiplayer, AI, audio and the menu shell are in; the 3D valley view, HUD and generated assets are being integrated.

---

## GENESIS classic (TypeScript)

**A living 3D civilization sandbox.** Thirty named villagers wake in a small valley. They work, trade, remember, gossip, pray and hold grudges. You are their god: a hand that can lift them, fields you can bless, weather you can break — and consequences you cannot script.

![The village at day](docs/screenshots/01-village-day.png)

**[Play the browser demo](https://w3ltraumaff3.github.io/genesis/)** · **[Setup guide](docs/SETUP.md)** · **[Design handoff](docs/01_PRODUCT_DESIGN.md)** · **[Release notes](docs/RELEASE_NOTES.md)**

### What is this?

GENESIS is a playable vertical slice of a god game built around one idea: the world should keep living whether or not you intervene.

- **An autonomous village.** Each villager has needs, ten traits, skills, money, inventory, goals, relationships and a bounded memory. They choose actions from utility scores you can inspect — including *why* they refused you.
- **A real economy.** Farmers, woodcutters, miners, craftsmen, merchants, builders, healers and elders produce, trade, pay taxes and receive wages. Every unit is tracked through an explicit source/sink ledger.
- **Divinity that is felt.** Witnessed miracles shift belief, gratitude, devotion and fear. Prayers appear at the shrine. Influence can be refused; commands breed fear; direct overrides bypass consent but are recorded.
- **A divine hand.** Pick people and buildings up, preview a safe drop, paint terrain and fertility, summon rain or fire, edit minds and relationships, answer petitions.
- **A private inner life.** People carry intentions, private thoughts and sometimes dreams grounded in their own needs, memories and grudges. The valley can whisper three possible threads for you to consider, and its chronicle is told from real public events. These are optional local-model voices: surprising, but never in control.
- **A deterministic engine.** Seeded PRNG, fixed tick order, stable IDs, canonical state hashes, command recording and replay verification. Rendering, networking and inference have no authority over the simulation.
- **Offline by default.** The whole game runs in your browser or on your machine. Ollama or a llama.cpp/OpenAI-compatible server is optional and strictly rate-limited.

| | |
|---|---|
| ![Inspector](docs/screenshots/02-inspector.png) | ![Rain](docs/screenshots/03-rain.png) |
| *Inspect needs, faith, memories and the reasoning behind an action.* | *Weather and miracles change the simulation, not just the sky.* |
| ![Night](docs/screenshots/04-night.png) | ![Fire](docs/screenshots/05-fire.png) |
| *Day/night, lanterns, rain and a shrine that catches prayers.* | *Divine fire is confirmed before it commits, and its consequences are recorded.* |

![AI settings](docs/screenshots/06-ai-settings.png)

*Model server host and port, live model discovery, the qwen3.8 default, consented pulls and full scheduler telemetry live in Settings.*

### Play

#### Browser-only (no server, no install)

The GitHub Pages demo runs the same TypeScript simulation in a Web Worker-free browser loop. Open the demo and play; the **Offline AI** badge means no inference is available, which is fully supported.

#### Local install (recommended for AI)

Requires **Node.js 22.12+** and npm 10.

```bash
git clone https://github.com/W3ltraumaff3/genesis.git
cd genesis
npm install
npm run dev
```

- Web client: <http://127.0.0.1:5173>
- Authoritative server: <http://127.0.0.1:3000>
- Production: `npm run build && npm start`, then open <http://127.0.0.1:3000>.

The server resolves `config/`, `data/saves` and `apps/web/dist` from the repository root, even when launched through npm workspaces.

#### Optional local reasoning

The simulation never needs a model. If you want villagers to reason with one:

```dotenv
# .env (gitignored; never commit it)
GENESIS_AI_ENABLED=1
GENESIS_AI_PROVIDER=ollama
GENESIS_AI_PROFILE=remoteBalanced
GENESIS_OLLAMA_ENDPOINT=http://127.0.0.1:11434
GENESIS_OLLAMA_MODEL=qwen3.8:27b-mtp-q4_K_M
```

Or use a llama.cpp / OpenAI-compatible server:

```dotenv
GENESIS_AI_PROVIDER=llamacpp
GENESIS_OLLAMA_ENDPOINT=http://192.168.1.50:1234/v1
GENESIS_OLLAMA_MODEL=your-model
```

In the UI, **Settings → Local AI** lets you set the model server's protocol, host and port, fetch the models that server actually has, test the connection, and pull an Ollama model after explicit confirmation. The default model is `qwen3.8:27b-mtp-q4_K_M`; nothing is downloaded automatically. When AI is off, the same surfaces use deterministic in-world fallbacks.

All requests pass through **one scheduler per endpoint**: one in-flight call, a bounded queue, reserved player slots, dedupe/coalescing, real-time expiry, rolling-hour start and token caps, minimum start interval, duty-rest math, a circuit breaker after timeouts, and explicit pause. There is **no cloud fallback**, and model output is treated as untrusted data: it can only propose whitelisted commands, which are previewed, revalidated and confirmed.

See [docs/05_LOCAL_AI.md](docs/05_LOCAL_AI.md) and [docs/SETUP.md](docs/SETUP.md).

### Controls

| Input | Action |
|---|---|
| Left click | Select a person/building, or use the active power |
| Right drag | Pan the camera |
| Wheel | Zoom |
| `W A S D` / arrows | Glide across the valley |
| `Space` | Pause / resume |
| `1` `2` `3` `4` | 1×, 2×, 5×, 20× speed |
| `Q` / `E` | Observe / Divine Hand |
| `Esc` | Cancel a grab or close a panel |

The palette groups powers into Hand, Creation, Nature, Miracles and Mind. The inspector exposes needs, faith, traits, bonds, memories, inventories and the last decision trace. The chronicle shows real causal links.

### Architecture

```mermaid
flowchart LR
  UI[React + Babylon.js] <-->|REST commands\nWS snapshots/deltas| Server[Fastify controller]
  Server --> Sim[Pure deterministic simulation]
  Sim --> C[Contracts: Zod / commands / events]
  Server --> Store[Atomic JSON saves + replay]
  Server --> Scheduler[Bounded AI scheduler]
  Scheduler --> Ollama[Ollama local/LAN]
  Scheduler --> LlamaCpp[llama.cpp / OpenAI-compatible]
```

```
packages/contracts      Zod schemas, commands, events, protocol, canonical hash
packages/content        names, presets, building/profession definitions
packages/simulation     pure engine: world, needs, actions, A*, economy, society, divinity, replay
packages/ai             scheduler, Ollama + llama.cpp + mock providers, prompts, offline translator
apps/server             Fastify REST/WS, save store, AI service, static client
apps/web                React UI + procedural Babylon.js scene (also builds for Pages)
apps/simulator-cli      headless runs and replay verification
tests/e2e               Playwright browser tests
tools/benchmark         multi-seed headless benchmark
```

No game engine code imports the UI, filesystem, network, wall clock or AI. Commands are the only input path; events carry immutable IDs and recorded causes. See the [ADRs](docs/decisions/).

### Tests and quality gates

```bash
npm run verify        # lint + typecheck + unit tests + production build
npm run test          # Vitest: contracts, simulation, scheduler, server
npm run test:e2e      # Playwright: browser selection, powers, console, hand, chronicle
npm run sim -- --days 30 --seed 42
npm run benchmark -- --seeds 20 --days 30 --preset new-beginnings
```

CI runs lint, typecheck, unit tests with coverage, the build, a headless simulation smoke, and Playwright. Separate workflows run **CodeQL**, **Dependency Review**, **npm audit**, **Trivy** (vulnerability/secret/misconfig SARIF), **OpenSSF Scorecard** and a nightly multi-seed simulation sweep. Releases publish a verified tarball, a CycloneDX SBOM, build provenance attestations and a signed-by-provenance GHCR container.

### Security

- Loopback bind by default; remote access is opt-in and **requires** a bearer token (`GENESIS_AUTH_TOKEN`), checked on every API call and WebSocket connection (token can be supplied as `?token=` once and is remembered per tab).
- Ollama/llama.cpp credentials stay in the backend. The browser never talks to a model endpoint directly.
- Restrictive CSP and security headers; 1 MiB body/WS limits; rate limits on mutating and AI endpoints.
- Save names are validated and resolved inside the save directory; writes are atomic with mode `0600`; files are schema-validated on load.
- No secrets in saves, replays, logs or the config API.
- See [SECURITY.md](SECURITY.md) for reporting.

### Status and honest limits

This is a vertical slice, not the full design document. The core loop, offline play, save/replay, causality, a complete browser UI and the bounded AI path work. **Not implemented:** mayor elections/factions, rumors, newspaper/biographies, births/deaths/inheritance, seasons beyond weather effects, multiple settlements, terraforming elevation/rivers, modding, or a divine creature.

- Performance: the headless engine and Playwright tests run on CPU/software rendering. No representative GPU frame-time benchmark was captured for this release; do not treat CI numbers as game performance.
- Endurance: the suite covers invariant-checked 10-day runs and CLI/benchmark runs up to 30 days. A 365-day claim is **not** made.
- Live inference: verified against a LAN Ollama host (96 GB VRAM class) with `qwen3.8:27b-mtp-q4_K_M` for natural-language commands, the oracle, private thoughts and the chronicle; verified same-machine with a smaller local Ollama model. The llama.cpp adapter is covered by a protocol test; its live endpoint was not running during verification.
- The Dockerfile is provided and built in CI/release; see [docs/RELEASE_NOTES.md](docs/RELEASE_NOTES.md) for what was verified where.
- The `docs/` folder is the original design handoff; it describes the target, not a claim that every feature shipped.

### License and assets

MIT. All in-game terrain, buildings, trees and villagers are **generated procedurally by original code**; no third-party game art, models, textures or audio are bundled. The three PNGs in `references/` are original concept references and are not runtime assets. Dependency and concept-art notes: [assets/LICENSES.md](assets/LICENSES.md).
