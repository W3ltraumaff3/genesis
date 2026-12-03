# GENESIS - mandatory agent instructions

GENESIS 2 is a Godot 4.7 settlement builder with a life-sim heart under `godot/` ([ADR 0007](docs/decisions/0007-godot-city-builder.md), [plan](plans/CITY_BUILDER_PLAN.md)). All new work goes there. The TypeScript game at the repository root is **GENESIS classic**: keep it building and green, fix only what breaks, add no features.

Before coding, read [`godot/docs/specs/README.md`](godot/docs/specs/README.md) (conventions, stream ownership, data contract, GPU lock) and the spec for your area. **Specs are the source of truth: change the spec first, then the code.** Maintain these requirements unless the product owner explicitly approves a change.

## Product priorities

1. **You build, they live:** a beautiful, readable settlement where every building visibly changes someone's life; something to decide every minute and something to watch between decisions.
2. **Easy to play together:** one download for Windows and Linux that non-developers can play solo, host (UPnP, LAN, password) and join; a dedicated server for always-on worlds.
3. **Deep but understandable systems:** needs, economy, social life, faith and goals with a readable cause and a fix for every problem; emergent, not scripted stories.
4. **Offline first, local AI optional:** the full game works without a model; with Ollama only the host needs it, under strict workload protection.
5. **Stable before big:** cut scope before compromising stability, performance or visual quality.

## Engineering rules

- **Godot 4.7.2, GDScript, static typing everywhere**; Forward+ with quality presets. Follow the conventions in `godot/docs/specs/README.md` §1.
- **Pure, deterministic simulation** (`godot/src/sim/`): no nodes, rendering, clock, network, file IO or AI; seeded RNG per system, stable ordering, fixed ticks. Every state change is a validated **command** applied at a tick boundary; the same path serves solo, host and clients. The host is authoritative; clients render a replica.
- **Data-driven content** in `godot/src/data/*.json`; no balance magic numbers in code. Player-facing text in English through `tr()`.
- **Never let an LLM directly mutate state, run tools, or interpret arbitrary code.** AI output is untrusted text: it is sanitised, and becomes a change only through the normal command path (preview, validation, confirmation).
- **One central AI scheduler per configured endpoint** handles all inference (dialogue, backstories, petitions, chronicle, commands). Enforce wall-clock caps, concurrency, queue size, expiration, token bounds, backpressure and duty cycle. **Player-first admission (ADR 0006):** player requests go to the head of the queue and skip the background pacing gates (minimum start interval, duty rest, duty window), but never interrupt an in-flight request and never bypass hard limits (single in-flight call, circuit breaker, pause, timeouts, token bounds, hourly start and token caps). Background work leaves `player_reserve_fraction` of the hourly caps for players; P0 requests are served round-robin between players. **No cloud fallback. Offline procedural fallback is mandatory.** Prompts carry in-game facts only; never log prompts, answers or keys.
- **Same-machine play is first-class**, including game and model sharing one GPU: conservative defaults, adjustable quality, user-controlled AI pause, explicit diagnostics in Settings only. Do not claim a hardware power cap from scheduler settings.
- **God powers work through the normal UI without AI.** Suggestions, coercive commands and direct overrides stay separate; explicit interventions are recorded.
- **Assets:** original, procedural or appropriately licensed, with an attribution record per asset (`godot/assets/**/CREDITS.md`). No placeholder cubes as final art. Review real screenshots (day, golden hour, night; wide and close) for visual changes; take the GPU lock for GPU-heavy jobs.
- **Networking:** self-hosted only (ENet UDP 24713, LAN 24714, UPnP); validate every client message on the host; passwords never cross the wire. Bump `Net.PROTOCOL_VERSION` with every wire-format change.
- **Security and privacy:** no secrets in code, prompts, fixtures, logs or saves; local-first, remote access only by explicit opt-in. Never touch unrelated repos, company data or production services. Do not silently spend API credits or run uncontrolled autonomous loops.
- **Tests with every change:** headless tests in `godot/tests/godot/` must stay green (`run_tests.gd`), plus `tools/net_smoke.py` for networking and `tools/release/smoke_export.py` for export changes. Keep CI green; never claim an unrun test passed.
- **Worktrees and file ownership** per `godot/docs/specs/README.md` §2; shared contract changes need the coordinator. Small, coherent commits in English ending with the `Co-Authored-By` trailer.

## Release

Releases come from `v*` tags through `.github/workflows/release.yml` (tests, exports for Windows, Linux and both dedicated servers, packaged smoke test, **draft** GitHub Release). Keep `godot/README.md` (player guide) and `docs/RELEASE_NOTES.md` current; the notes record what was actually run and verified, and name what was not. Before a release: full Godot test suite, net smoke, export smoke, a same-machine Ollama smoke (`tools/ai_live_smoke.gd`) and a visual review on real hardware.

Report assumptions, blockers, deferred features, test evidence, screenshots and costs. A handoff or spec is not evidence that a feature has been built: verify actual behaviour.
