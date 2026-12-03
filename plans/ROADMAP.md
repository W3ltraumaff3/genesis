# Seven-day delivery roadmap

> **Superseded (2026-12-03):** this roadmap delivered GENESIS 0.1. The next version is a Godot rewrite with a city-builder direction and multiplayer; see [CITY_BUILDER_PLAN.md](CITY_BUILDER_PLAN.md) and [ADR 0007](../docs/decisions/0007-godot-city-builder.md).

Start immediately after verifying credit expiration and provider configuration. Days are relative to actual start. Maintain main as a playable build; no mandatory calendar date or claim of feasibility. This is an ambitious vertical slice; if a gate slips, stop adding features and cut P1/P2.

| Day | Main milestone | Parallel work | Exit gate |
|---|---|---|---|
| 1 | T00 foundation and visual target | T01 engine skeleton, T02 asset/scene spike | Browser renders attractive seeded terrain; contracts and mock data committed |
| 2 | Living village | T01 movement/actions; T02 animated population; T03 economy | 30 characters move, eat, sleep, work in integrated build |
| 3 | First playable build | T03 trade; T04 social and divinity; T05 core UI | Pause/speed, inspect, resource intervention, events, save/load; tag v0.1 |
| 4 | God game | T04 prayer/belief/autonomy; T05 divine hand/powers; T02 art polish | Physical god interactions and visible citizen reactions offline |
| 5 | Local intelligence | T06 scheduler, providers, settings and god console; T05 integration | Same-machine/remote configuration, offline fallback, real-time caps tested |
| 6 | Balancing and beauty | T07 scenario runs; T02 day/night/weather polish; T08 integration | Reproducible tests, attractive screenshots, smooth controls, no P0 blockers |
| 7 | Release | T08 packaging/review; T07 fixes | P0 gate report, native startup, offline preset, local AI setup, tagged release candidate |

## Dependency graph

T00 -> T01, T02, T03, T04, T05, T06 (contracts allow mock-driven work). T01 -> T03/T04 engine integration; T01/T02/T03/T04 -> T05 real integration; T05/T06 -> natural language command UI. T01/T03/T04 -> T07 headless tests; all -> T08 release. T07 begins with tests early, not only day 6.

## Ownership

Coordinator owns shared contracts and merges. Stream A owns simulation engine, economy, society, divinity (T01/T03/T04). Stream B owns art/renderer/UI (T02/T05). Stream C owns server, persistence and AI integration (T05 server side/T06). QA owns tests/benchmarks (T07), integration coordinator T08. Split overlapping task ownership by exact paths in T00. Use separate Git worktrees and branches, mock interfaces while blocked; shared interface changes require approval and coordinated merge. Maximum 3 active coding sessions initially.

## Scope decisions

P0: small beautiful village, core economy/social simulation, god powers/prayers, causal inspector, save/replay, local AI scheduling and optional natural-language commands. P1 if gates pass: politics, rumor networks, newspaper, biographies, ambient audio, birth/death expansion, faith economy, detailed seasons, clone/compare. P2: multiple settlements, complex terraforming, divine creature, incarnation, technology, modding. Prioritize a handful of polished, responsive powers over large superficial lists. If time slips, reduce procedural terrain variation/number of buildings, simplify governance and dialogue, keep essential visual quality and offline/local scheduling intact; report any P0 exception explicitly.
