# 0007 - Godot rewrite for the city-builder direction

- Status: Accepted (product owner, 2026-12-03)
- Plan: [plans/CITY_BUILDER_PLAN.md](../../plans/CITY_BUILDER_PLAN.md)

## Context

The product owner wants GENESIS to become a small-scale settlement builder with a life-sim heart ("Sims in SimCity"), playable alone or with friends, in a world big enough for several towns, and as beautiful as possible. Hosting and joining must be easy for players who are not developers. The current game is a TypeScript monorepo (Node/Fastify server, React/Babylon.js browser client).

## Decision

- Rewrite the game in **Godot 4.7 (GDScript)** under `godot/`, with the Forward+ renderer.
- Multiplayer is self-hosted and built in: ENet over UDP 24713, UPnP, LAN discovery, listen and dedicated servers (patterns from the Brandmauer project), extended with join-any-time, persistent worlds, interest management and state checksums.
- Keep the proven principles from ADRs 0001–0006: deterministic, command-driven simulation with replay; host-authoritative state; a single bounded AI scheduler with player-first admission; offline fallbacks; local-first security.
- Assets are generated locally (Flux 3 Klein images, Pixal3D image-to-3D, Blender cleanup scripts) with credits per asset.
- The TypeScript game stays available as "GENESIS classic" until the Godot build reaches parity, then moves to `legacy/`.

## Consequences

- One executable for solo, host and join; only the host needs Ollama for AI.
- No browser build of the new game.
- The simulation, UI and networking are reimplemented; tests are rewritten as headless Godot tests.
- Two codebases coexist for a while; new features go only into the Godot build.
