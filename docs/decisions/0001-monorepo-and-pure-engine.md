# 0001 - npm-workspace monorepo with a pure simulation engine

- Status: Accepted
- Date: 2026-12-02

## Context

GENESIS needs one authoritative simulation shared by the server, the headless CLI and, when present, the browser client. Replay and deterministic hashes require the engine to be free of UI, network, filesystem and wall-clock dependencies. Contracts, content and AI also need to be usable without importing Fastify or Babylon.js.

## Decision

Use npm workspaces with `packages/*` and `apps/*`:

- `packages/contracts` - Zod schemas, constants, command/event/protocol types, canonical JSON and the FNV-1a state hash.
- `packages/content` - names, presets, structure definitions and production rates.
- `packages/simulation` - pure engine: `createWorld`, `stepWorld`, actions, A*, needs, economy, society, divinity, events, snapshots, commands and replay.
- `packages/ai` - provider contract (Ollama, mock, disabled), bounded scheduler, prompts and the offline NL translator.
- `apps/server` - the only app that owns the clock loop, filesystem persistence, HTTP/WebSocket and the Ollama endpoint.
- `apps/simulator-cli` - headless runs and replay verification.
- `apps/web` - React/Babylon client with Vite configuration, the procedural scene, UI and a browser-only solo mode used by GitHub Pages.

Workspace packages export TypeScript sources directly (`main`/`exports` point at `src/index.ts`); only the web client needs a Vite build. One root lockfile pins the whole dependency graph.

## Consequences

- The engine is testable headless and cannot accidentally import server or UI code.
- A contract change is a cross-package change; schemas, replay format and protocol version must stay in sync.
- Node runs TypeScript through `tsx`; there is no separate package compilation step.
- The Docker runtime installs production dependencies and runs `tsx apps/server/src/index.ts`.
- The browser client builds independently; the server serves the same build from `apps/web/dist`.
