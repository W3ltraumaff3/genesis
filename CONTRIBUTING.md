# Contributing to GENESIS

Thanks for helping. GENESIS is a local-first, deterministic civilization simulation. Changes must preserve offline play, replayability and the loopback-by-default security posture.

By participating you agree to the [Code of Conduct](CODE_OF_CONDUCT.md).

## Setup

Prerequisites: Node.js >= 22.12 (see `.nvmrc`), npm 10 and Git. Ollama is optional and only needed to exercise the live AI provider. Docker is optional.

```bash
npm install
npm run dev
```

`npm run dev` starts the Fastify server on `http://127.0.0.1:3000` and the Vite web client on `http://127.0.0.1:5173`. The server pauses the simulation when no client is connected by default (`server.pauseWhenNoClients`).

| Command | Purpose |
| --- | --- |
| `npm run verify` | `lint` + `typecheck` + `test` + `build` |
| `npm test` | Vitest unit and integration tests |
| `npm run test:coverage` | Vitest with V8 coverage |
| `npm run test:e2e` | Playwright end-to-end suite |
| `npm run sim -- --days 30 --seed 42` | Headless deterministic simulation |
| `npm run build` | Vite production build of the web client |
| `npm start` | Start the `@genesis/server` workspace (API; see the working-directory note in the setup guide) |

See [docs/SETUP.md](docs/SETUP.md) for configuration, Ollama, Docker and save locations.

Current checkout note: `apps/web` contains game-state and Babylon scene sources, but no Vite entry point (`index.html` or `src/main`), `vite.config.ts`, `playwright.config.ts` or `e2e/` suite. Until those land, `npm run build` and `npm run test:e2e` cannot succeed. Run `npm run lint`, `npm run typecheck` and `npm test` while working on the server, simulation, AI or CLI.

## Architecture map

| Path | Responsibility |
| --- | --- |
| `packages/contracts` | Zod schemas, constants, command/event/protocol types, canonical JSON and the FNV-1a state hash. |
| `packages/content` | Names, difficulty presets, structure definitions and production rates. |
| `packages/simulation` | Pure engine: `createWorld`, `stepWorld`, actions, needs, A*, economy, society, divinity, events, commands, snapshots and replay. |
| `packages/ai` | Provider contract (Ollama, mock, disabled), bounded scheduler, prompts and the offline natural-language translator. |
| `apps/server` | Authoritative real-time loop, Fastify REST/WebSocket app, configuration, persistence and `AiService`. |
| `apps/web` | React and Babylon.js client: game state, solo mode and the 3D scene. This checkout does not yet include a Vite entry point or configuration. |
| `apps/simulator-cli` | Headless runs, metrics output and replay verification. |

The server is the only application that owns the wall clock, filesystem and network. The simulation package must not import from `apps/` or from Node-only modules.

## Deterministic simulation rules

The engine in `packages/simulation` must produce identical state for the same seed, world options and command log.

- Do not use `Math.random`, `Date`, `Date.now`, `performance.now`, timers, network, filesystem or DOM APIs in the tick path.
- Randomness comes only from `Rng` (`packages/simulation/src/rng.ts`), seeded from `WorldState.rngState`. Persist the updated state back to `state.rngState`.
- Keep ordering stable: iterate characters through `sortedCharacters`, break ties by id, and keep A* neighbour order and heap tie-breaks fixed. Do not rely on object key insertion order or locale-dependent sorting.
- All state changes go through the command layer: define the Zod schema in `packages/contracts/src/commands.ts`, handle it in `packages/simulation/src/commands.ts`, and apply batches atomically. The server and AI must never mutate `WorldState` directly.
- Wall-clock use is allowed only for server pacing and broadcast, and for snapshot/report metadata (`savedAt`, `elapsedMs`). It must never influence simulation state.
- Accepted commands are recorded for replay. If you change simulation behaviour, update or add a replay/hash test and consider whether the protocol or schema version must change.

## AI provider changes

Every model call goes through `AiService` and `AiScheduler` (`apps/server/src/aiService.ts`, `packages/ai/src/scheduler.ts`). Do not add direct `fetch` calls to Ollama from routes, the UI or the simulation. Do not bypass queue limits, reserved player slots, background expiry, rolling-hour starts or tokens, duty rest, timeouts or the circuit breaker.

Model output is untrusted. Parse and validate it, then express accepted decisions as whitelisted `setPlan` commands. Keep the offline translator, mock provider and disabled provider working. Do not add an automatic cloud fallback.

## Tests

- Add tests with every behaviour change. Use Vitest; server tests can use `buildApp({ startLoop: false })` and `app.inject`.
- Determinism: run the same seed and command log twice and compare `hashWorldState`.
- Commands: cover success, atomic rollback on an invalid command, and out-of-bounds or missing targets.
- Scheduler: use the injectable clock and cover queue caps, expiry, dedupe/coalescing, duty rest, token budgets, timeouts and the circuit breaker.
- UI or visual changes need Playwright coverage and screenshots once the web client and e2e suite are present.
- Do not claim a test passed unless you ran it. State the exact command and result.

## Commits and pull requests

- Keep commits coherent and use imperative, scoped subjects such as `simulation: fix A* tie-break` or `server: rate-limit save routes`.
- Keep pull requests focused. Describe the behaviour change, the tests you ran and any replay, protocol or migration impact.
- Fill out `.github/PULL_REQUEST_TEMPLATE.md`, including screenshots for visual changes.
- Do not force-push shared branches or rewrite other contributors' commits.
- Never commit `.env`, `GENESIS_AUTH_TOKEN`, `GENESIS_OLLAMA_API_KEY` or other secrets. `.env.example` is the only tracked environment example.
- Update documentation and ADRs when behaviour or contracts change.

## Questions

Open a GitHub issue for usage questions that are not covered by [docs/SETUP.md](docs/SETUP.md). Report vulnerabilities privately as described in [SECURITY.md](SECURITY.md).
