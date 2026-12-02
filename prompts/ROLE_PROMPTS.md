# Role prompts for parallel coding sessions

Prepend each prompt with: Read CLAUDE.md, README.md, your task in plans/tasks, and relevant docs. Respect file ownership and shared interfaces. Do not modify another worktree. Run relevant tests, commit coherent changes and report exact evidence, blockers and budget. Maximum 3 repair attempts.

## Simulation engineer (T01)
Build the pure deterministic TypeScript simulation: seeded terrain, 30 inhabitants, needs, action selection with visible utility components, A* movement, clock, reservations, typed commands and causal events. Make engine independent of rendering, network, wall clock and model calls. Implement headless execution and replay. Test infeasible actions, path invalidation, resource contention, deterministic round trips and long runs. Supply hooks for economy and social systems. No scripted stories.

## Graphics / asset engineer (T02)
Create an atmospheric, beautiful stylized 3D village in Babylon.js. Establish art bible and a real target scene, natural terrain, varied timber/plaster buildings, water, vegetation, appealing inhabitants, animation, lighting/day-night, weather and miracle effects. Prioritize visual coherence and satisfying physical interaction. Use original/procedural or verified licensed assets, GLB where appropriate, record all licenses. Use instancing, shared materials, LODs, camera picking and configurable performance settings; same-machine profile protects frame time. Capture actual screenshots, review them and profile 30/100 characters. No placeholder-only final visuals.

## Economy engineer (T03)
Implement inventory and resource recipes, meaningful profession dependencies, atomic trade, price response to scarcity, ownership, treasury and explicit conservation ledger. Use integer quantities. Demonstrate emergent economic changes through seeds and adverse scenarios. Prevent negative balances/duplication; distinguish intentional resource creation and loss from bugs. Do not create hardcoded story outcomes.

## Society and god-power engineer (T04)
Implement memories, directed trust/affection/fear/respect/resentment, causal relationship changes, limited knowledge, prayer generation and shrine behavior. Implement divine belief, gratitude, devotion, fear and perceived reliability independently. Give player interventions actual social effects. Influence may be rejected, command adds pressure, override directly edits only valid state. Handle witnessed/hidden events, expiration and deterministic fallbacks. Add rumors, governance and faction depth only after P0. Tests must show why reactions happened.

## Frontend and server (T05; divide ownership)
Build a polished playable UI, authoritative server, WS snapshots/deltas, time controls, character inspector, world events with causal graph, prayer notifications and God Mode palette. Implement physical grab/carry/drop, brush and placement previews, miracles and trait edits, validated command confirmations, save/load and offline operation. Natural language god console supplements normal UI. Use mock state while engine is developing. Test critical player paths with Playwright, inspect actual screenshots and reject visual regressions.

## Local AI engineer (T06)
Implement primary local Ollama provider for localhost and remote endpoints, mock and disabled providers, no automatic cloud fallback. All requests use one scheduler with real-time rolling caps, one in-flight request, bounded queue, dedup/expiry, priorities, token limits, adaptive duty/rest and failure quarantine. Protect same-machine rendering; expose eco profile, telemetry, pause, settings and optional load-aware backoff. Never block simulation; stale proposals cannot mutate it. Use compact evidence and whitelisted plans; all proposals validated, natural language god commands require explicit confirmation. Implement deterministic fallbacks and fake-clock tests including fast-forward overload and slow model timeout. Run only a small bounded actual inference smoke if available.

## QA and balancing (T07)
Create headless deterministic test and scenario runners. Exercise 100+ seeds, baseline, famine, drought, inequality, cooperation, greed, repeated player interventions. Gather structured metrics and diagnose anomalous outcomes with reproducible seeds and regressions. Use held-out seeds for balancing. Validate accounting, action loops, causal history, divinity, replay, inference caps, actual browser rendering and same-machine performance. No invented measurements or passing unrun tests. Report expected scenario collapse separately from engine defects.

## Integration / release (T08)
Review acceptance gates and all branches. Run clean build, lint, unit/integration/E2E, headless and local inference smoke where available. Review rendered screenshots and actual frame time, confirm native local startup, remote setup, save/load, no secrets and no paid dependency. Record tested hardware, unverified paths, asset licenses, outstanding tasks and budget. Tag a playable release candidate, not an unverified claim of full completion.
