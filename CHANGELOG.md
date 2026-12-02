# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [0.1.0] - 2026-12-02

### Added

- Deterministic seeded simulation: one simulated minute per tick, fixed system order, mulberry32 random state stored in the world, stable character and pathfinding ordering, and FNV-1a hashes of canonical state.
- A default settlement of 30 villagers with needs, ten traits, utility-scored actions, memories and A* pathfinding.
- Economy and market for food, wood, stone and tools, including dynamic prices, taxes, wages, external trade and an explicit source/sink ledger with conservation checks.
- Relationships across affection, trust, respect, fear and resentment, plus memories, prayers and divine reputation (belief, fear, benevolence, gratitude, devotion and reliability).
- God powers through validated commands: hand move for people and buildings, spawn resource, spawn citizen, place structure, paint terrain and fertility, weather, bless, curse, fire, trait/relationship/profession edits, suggestion and command, prayer response, and policy changes.
- Causal event log with typed events, participants, causes, visibility and a causal-chain API.
- Save and load with versioned JSON snapshots, atomic writes, save-name validation, size limits and a bounded number of files.
- Command recording and replay, including starting and final state hashes and a headless replay verifier.
- Bounded AI scheduler with one in-flight request, a bounded queue, reserved player slots, dedupe/coalescing, background expiry, rolling-hour start and token caps, minimum start interval, duty rest and a circuit breaker.
- Ollama (local or LAN), llama.cpp / OpenAI-compatible, mock and disabled reasoning providers. AI is optional, disabled by default and has no automatic cloud fallback.
- Model settings in the UI: protocol, host and port, live model discovery from the configured server, connection testing, a one-click consented Ollama model pull, and `qwen3.8:27b-mtp-q4_K_M` as the default model.
- Structured JSON outputs (Ollama `format` schemas) plus Zod revalidation for natural-language intents, strategy, oracle, chronicle and inner-voice responses.
- The valley oracle (three grounded, low/medium/high-risk suggestions that must be taken to the console), a chronicle told only from public events, and private thoughts/dreams per villager. All are optional local-model voices, disclosed in Settings and never state-mutating.
- Surface AI intentions with rationale and source, while keeping in-world prose free of technical labels; Settings → About carries the explicit AI disclosure.
- Natural-language god console with JSON-validated intents, server preview, a confirmation token tied to the state revision, and a deterministic offline translator when the model is unavailable or disabled.
- Fastify REST and WebSocket server with full snapshots, compact deltas, resync, health and metrics endpoints, authenticated remote mode, rate limits and security headers. The server can serve the built web client.
- React and Babylon.js web client: procedural terrain, river and pond, modular buildings, animated villagers, day/night sky, shadows, rain/drought overlays, fire, the divine-hand interaction, palette, inspector, chronicle, oracle, settings, saves and a fully offline solo mode.
- Dockerfile and `docker-compose.yml` for a local container run with a non-root user, a health check and a persistent data volume.
- GitHub Actions for CI (lint, typecheck, unit, build, headless smoke and Playwright), CodeQL, Dependency Review, npm audit, Trivy SARIF, OpenSSF Scorecard, a nightly multi-seed sweep, GitHub Pages and attested releases with SBOM and a GHCR container.

### Changed

- The repository is an npm-workspaces monorepo. Contracts, content, simulation and AI are consumed as TypeScript sources; only the web client requires a Vite build.
- Runtime configuration is loaded from the repository root (`config/genesis.json`), with `.env` and real-environment overrides, and validated by Zod. The server resolves its root from the module location, so npm workspace launches behave like direct launches. Secrets come only from the environment.
- The simulation advances on fixed logical ticks and does not depend on rendering, network latency or inference latency. AI decisions enter the world only as validated `setPlan` commands.
- AI settings apply immediately, while server bind settings require a restart and the world seed applies to newly created worlds.

### Security

- The server binds to loopback by default. Remote access is opt-in and requires `GENESIS_AUTH_TOKEN`; configuration loading refuses to start in remote mode without a token.
- REST and WebSocket access are authenticated in remote mode, with `/api/health` left public.
- Browser security headers include CSP, `X-Content-Type-Options`, `X-Frame-Options`, referrer and permissions policies. CORS is restricted to local Vite origins. Request bodies and WebSocket payloads are capped at 1 MiB, and mutating or AI endpoints are rate-limited.
- Save names are restricted and resolved inside the save directory; writes are atomic with mode `0600`; file size and count are capped; loaded JSON is schema-validated.
- Ollama credentials stay in the backend and are never returned by the config/status API. Model output is treated as untrusted data, validated with Zod and reduced to whitelisted commands. Model output cannot execute code or mutate state directly.
- No automatic cloud fallback. Snapshots and replays contain world data and commands, not tokens or API keys, and secrets are not written to application logs.

### Known limitations

- This is a vertical slice. Politics/factions, rumors, births/deaths/inheritance, seasons beyond weather, multiple settlements, advanced terraforming, modding and the divine creature are not implemented.
- No representative GPU frame-time benchmark is included. Browser tests ran in headless Chromium on software rendering; headless simulation timings are CPU timings, not game performance.
- No 365-day endurance run is included. Automated runs cover invariant-checked 10-day tests and 30-day CLI/benchmark runs.
- Live inference was verified against a LAN Ollama host with `qwen3.8:27b-mtp-q4_K_M` and a smaller same-machine Ollama model. The llama.cpp adapter has a protocol test but its live endpoint was not running during verification. Not every hardware/provider combination was exercised.
- The Docker image configuration is provided and is exercised by the release workflow; it was not built locally in this environment because the Docker daemon was unavailable.
- Test evidence, hardware and timings are recorded in `docs/RELEASE_NOTES.md`. No performance or endurance claim is inferred from CI alone.
