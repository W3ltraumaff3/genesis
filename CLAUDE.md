# GENESIS - mandatory agent instructions

Read the README, design docs, roadmap and your assigned task before coding. The latest approved design in this package supersedes the earlier 2D Canvas proposal. Maintain these requirements unless the product owner explicitly approves a change.

## Product priorities

1. A beautiful living 3D miniature civilization with an immediately enjoyable god-mode interaction loop.
2. Deep, understandable emergent behavior and consequential interventions; not scripted character stories.
3. Offline playability and local Ollama support on the same machine or remote host, with strict workload protection.
4. A stable playable vertical slice in seven days. Cut P1/P2 scope before compromising P0 quality.

## Engineering rules

- TypeScript monorepo; React/Vite, Babylon.js, Node/Fastify, WebSocket; Zod runtime validation; Vitest and Playwright. Use current compatible pinned versions, verify documentation, commit lockfile. Prefer standard tools over bespoke infrastructure.
- No engine dependency on UI, network, filesystem, wall clock or AI. Seeded PRNG, stable ordering, fixed ticks; record all accepted commands and AI proposals for replay.
- Commands are validated, atomic at simulation boundaries, auditable, and have explicit sources/sinks. Never let an LLM directly mutate state, run tools, or interpret arbitrary code.
- All inference passes one central scheduler per configured Ollama endpoint, including player dialogue, natural language commands and diagnostics. Enforce wall-clock caps, concurrency, queue size, expiration, token bounds, backpressure and duty cycle. Player-first admission (ADR 0006): player requests go to the head of the queue and skip the background pacing gates (minimum start interval, duty rest, duty window), but never interrupt an in-flight request and never bypass hard limits (single in-flight call, circuit breaker, pause, timeouts, token bounds, hourly start and token caps). Background work leaves `playerReserveFraction` of the hourly caps for the player. No cloud fallback. Offline procedural fallback is mandatory.
- Same-machine deployment is first-class, including when rendering and inference share a GPU or unified memory. Conservative defaults, adjustable quality, user-controlled AI pause and explicit diagnostics. Do not claim a hardware power cap from scheduler settings.
- All god powers must work through conventional UI without AI. Separate suggestions, coercive commands and direct overrides. Explicit interventions are recorded in causal history.
- Use original/procedural or appropriately licensed assets with attribution records. Do not ship placeholder cubes as final art. Review real browser screenshots at day/night, wide and close views. Visual fidelity is not optional.
- No secrets in code, prompts, fixtures, logs or frontend. Default to loopback services; remote access requires explicit opt-in and safe network configuration. Never touch unrelated repos, company data or production services.
- Do not silently spend API credits. Verify provider rates and account balance; limit task sessions and retries; stop before budget exhaustion. Do not use blanket approval bypasses or uncontrolled autonomous loops.
- Write tests with every feature. Use worktrees and file ownership; shared contract changes require coordinator approval. Keep main build green; commit coherent increments.
- Report assumptions, blockers, deferred features, test evidence, screenshots and costs; never claim an unrun test passed.

## Workflow

T00 creates and freezes interfaces, scaffolds repo, validates tooling, builds a minimal scene, defines task ownership. Then parallelize up to three implementation streams. Each task: read spec -> implement -> test -> independent review -> repair (max 3 attempts) -> integrate. If blocked, record exact issue and stop the failing loop. Update task status and ADRs. Use `plans/ROADMAP.md` for go/no-go milestones.

## Release

Run offline and local Ollama smoke tests, deterministic replay, high-speed load tests, UI E2E, performance and visual review. Package local startup instructions and offline demo presets. The implementation agent must verify actual behavior; this handoff is not evidence that any feature has been built.

Inspect `references/README.md` and the original concept images before graphics work. Use the settlement image as the primary aesthetic target; verify actual browser rendering and same-machine Ollama performance.
