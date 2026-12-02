# 0002 - Deterministic ticks, commands and replay hashes

- Status: Accepted
- Date: 2026-12-02

## Context

Determinism lets players reproduce a world from a seed and command log, and lets tests detect unintended simulation changes. The server runs a real-time loop, but simulated outcomes must not depend on how fast that loop runs or on the host clock.

## Decision

- Fixed ticks: one tick is one simulated minute (`TICKS_PER_DAY = 1440`). `stepWorld` advances exactly one tick in a fixed order: environment, needs and structure wear every 10 ticks, sorted character actions, daily economy, daily society and hourly prayers.
- Seeded randomness: `Rng` is mulberry32. Its uint32 state lives in `WorldState.rngState` and is written back after each tick. The engine does not use `Math.random`.
- Stable ordering: characters are iterated through `sortedCharacters`; ties break by id; A* uses a fixed four-neighbour order and deterministic heap tie-breaks.
- Commands: `packages/contracts` defines a Zod discriminated union. `applyCommands` clones the state, validates and applies the whole batch, and returns the original state unchanged on any failure. Accepted commands carry a source and are recorded by `ReplayRecorder`.
- Replay: `replayWorld` recreates the world from seed, preset, population and size, applies commands at their recorded ticks in sequence, and compares the FNV-1a hash of canonical JSON with `finalHash`.
- AI decisions enter as validated `setPlan` commands, not direct mutations.
- Wall clock is confined to server pacing and broadcast, and to metadata such as `savedAt` and `elapsedMs`. It never changes world state.

## Consequences

- Replays and tests can compare a single 16-hex-character state hash.
- Every new state field must be deterministic, JSON-serializable and included in snapshots.
- Batch commands are atomic; partial application is impossible.
- Deep cloning and hashing cost time on large states, and replay files are capped at 100,000 commands.
- Unordered iteration, wall-clock input or platform-dependent floating-point behaviour is a determinism bug and fails replay verification.
