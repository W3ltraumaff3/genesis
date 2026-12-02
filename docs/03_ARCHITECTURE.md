# 03 - Architecture and deployment

## Stack

TypeScript npm workspaces; React + Vite UI; Babylon.js rendering with WebGL 2 default/fallback and optional WebGPU; Node.js + Fastify server; WebSocket snapshots/deltas and REST for setup/save/config; Zod schemas; versioned JSON snapshots + NDJSON history; Vitest, Playwright. Pin compatible dependencies, verify documentation. Optional Docker Compose; native Node install is the primary same-machine path. No Docker GPU setup needed for Ollama installed on host.

```mermaid
flowchart TD
  UI[Browser: React and Babylon.js] <-->|WebSocket / REST| Server[Fastify simulation controller]
  Server --> Engine[Pure deterministic simulation]
  Engine --> Events[Typed events and commands]
  Server --> Store[Snapshots and history]
  Server --> Scheduler[Bounded AI scheduler]
  Scheduler --> Provider[Ollama local or remote]
  Provider --> Scheduler
  Scheduler -->|Validated proposal at tick boundary| Server
```

Rendering and simulation are separate; interpolation, particle effects and sounds have no authority over game state. Engine may run in a worker thread if profiling shows server responsiveness issues; do not prematurely distribute systems. Headless CLI calls the same engine. WebSocket has initial full snapshot, monotonic sequence numbers, subsequent compact deltas, resync on gaps, bounded client buffers; do not broadcast every engine tick. Send approximate 5-10 updates/second and render at browser frame rate. Validate all commands server-side. Local server default bind 127.0.0.1. Remote game access explicit, protect with authentication/network firewall or trusted private network; never expose unauthenticated Ollama to public internet. No browser direct API calls to Ollama; backend handles credentials and endpoint allowlist.

## Deployment profiles (all mandatory)

A. All-in-one: browser, Node simulation server and Ollama on one Windows or Linux computer, `http://127.0.0.1:11434`; same GPU/CPU/RAM may serve graphics and inference. Conservative inference and graphics defaults; user can set independent caps. Do not force a second machine or container.

B. Local game + remote Ollama: browser and server on gaming PC, Ollama configurable LAN endpoint on another host. Same scheduler and bounded queue; network errors fall back offline. Do not send private data to a cloud endpoint implicitly.

C. Split: browser on player PC, simulation server on host, Ollama on same host or another LAN machine. Simulation may persist when browser closes if user explicitly enables unattended mode. Default pause when no client for all-in-one. Remote access opt-in. If containerized, document how to resolve host Ollama on each OS (host.docker.internal where supported, explicit host-gateway/host address otherwise); never assume container localhost means host.

D. Offline: all providers disabled, no inference network traffic; full core gameplay.

Support a provider configuration wizard with model selection, connectivity test (bounded and explicit), latency benchmark, and restart/reload behavior. No model downloads without consent. Avoid changing global Ollama daemon configuration when shared. Same-machine profile may choose lower shadow resolution, capped FPS, lower effects, no heavy GPU profiling assumptions. Model memory residency can affect game even while idle; show guidance and let user configure keep_alive. Do not unload another app's model or change global server settings automatically.

## Suggested repository

```
CLAUDE.md
README.md
docs/                     # this handoff and approved ADRs
plans/tasks/
packages/contracts/       # schemas, IDs, commands, events, protocol
packages/simulation/      # engine, world, characters, actions, economy, society, divinity
packages/ai/              # providers, scheduler, budgets, prompts
packages/content/         # presets, names, original content
apps/server/              # authoritative clock, persistence, HTTP/WS
apps/web/                 # Babylon scene, React UI, input, audio
apps/simulator-cli/       # headless runs and replay
tests/{integration,scenarios,e2e}/
tools/{assets,benchmark,budget}/
assets/                   # licensed/procedural assets and license manifest
```

## Contract outline (freeze in T00)

- WorldState: schemaVersion, seed, rngState, tick, entities, terrain, structures, market, treasury, policy, scheduledCommands, prayer records, history cursor.
- Character: stable ID, identity, appearance seed, position, traits, needs, goals, current action, inventory, skills, relationship map, divine state, memory IDs.
- Action: discriminated union of allowed action IDs with target, preconditions, duration, reserved resources, score components, effect and event causes.
- Command envelope: id, worldId, expectedRevision (where required), source (player/simulation/ai/replay), requestedTick, payload, optional requestId. Commands: Pause/SetSpeed at controller; SpawnResource, SpawnCitizen, MoveEntity, PlaceStructure, PaintTerrain, Weather, Bless, Curse, SetTrait, SetRelationship, SuggestGoal, DivineCommand, RespondPrayer, SetPolicy, etc. Whitelist schema and permissions per command; no arbitrary object patch.
- Event: immutable ID, tick, type, participants, causes, payload, visibility, importance.
- DecisionRequest: request ID, character/settlement scope, snapshot revision, relevant evidence IDs, feasible actions/goal IDs, deadline, priority, token estimate. DecisionResponse: chosen legal action or plan, bounded modifiers, rationale, optional dialogue, evidence IDs. Validate before applying; stale responses discarded or revalidated.
- WS messages: hello, snapshot, delta, event, commandAck/rejected, telemetry, resync. Command ACK reports acceptance or actionable rejection.
- Save files: atomic temp-write and rename; versioned metadata, snapshots, replay log; validate file names/path boundaries. API keys never stored in world saves.

## Tests and observability

Record tick duration, character decisions, WS bandwidth, FPS, draw calls, asset load time, inference duration, queue depth, rejection/expiry, duty cycle and actual token counts when available. Diagnostics must not expose secrets or full prompts by default. UI and CLI share scenario schema. Headless runner accepts seeds, days, profile, interventions and writes JSON/CSV aggregated metrics. No LLM by default for batch runs.
