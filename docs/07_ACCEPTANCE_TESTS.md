# 07 - Acceptance tests and release gates

These are proposed target criteria, not results. Implement automated tests, record commands, actual results and hardware. Mark unmet gates honestly. Release vertical slice rather than claim full roadmap complete.

## P0 release gate checklist

- [ ] One documented native startup path on Windows and Linux (test available OS, disclose untested OS); local browser opens playable seeded 3D world, no paid key needed.
- [ ] 30 named autonomous inhabitants survive/work/trade/socialize/pray in baseline without player intervention; no engine exceptions over 365 simulated days, report mortality and economy. Scenario collapse may be valid; baseline should remain broadly viable.
- [ ] Pause, speed, select/follow, inspect needs/traits/relations/memories/current action, event history and genuine cause links.
- [ ] God hand grab/carry/drop with valid target and rejection of invalid placement; spawn, paint resources/fertility, bless/heal, curse, weather and fire; character edits; influence/command/override; prayer response and witnessed belief/fear changes. Every power works offline.
- [ ] Save/load round trip, restart from seed, replay accepted commands with matching state hash (exclude nondeterministic telemetry and wall-clock metadata). Version and invalid file handling.
- [ ] Local Ollama on SAME machine (localhost) and remote endpoint configured without rebuilding. Mock remote and same-machine tests; actual smoke test where Ollama available, disclose if unavailable. Disabled provider never sends network requests. Natural language god proposals validated and confirmed; normal UI fallback.
- [ ] Inference limits enforced across autonomous requests and player requests, no runaway queue on fast-forward, slow model never stalls simulation or rendering. Explicit AI pause and telemetry.
- [ ] 30/100 character rendering and headless performance measured separately, actual device/settings documented. Same-machine contention test with model resident and active; graphics profile adjustable. 60 FPS target at 1080p, 30 FPS lower profile on tested hardware; report frame-time percentiles and missed targets.
- [ ] Actual browser screenshots reviewed against art bible: wide/close, day/night, disaster, god-hand feedback, inspector; no final placeholder-only scene. Asset licenses documented.
- [ ] Build/lint/unit/integration/browser tests pass; no leaked secrets, arbitrary code execution by model, or automatic cloud fallback.

## Automated scenarios

T01 engine: deterministic seed; same RNG after snapshot; stable order; path blocked/unreachable; resource reservation and cancellation; no illegal movement; long simulated run; action loop detection and interruption; no negative needs or inventory; god placement valid/invalid; atomic commands and no partial mutation on validation failure.

T03 economy: production/consumption accounting, conservation including explicit sources/sinks, no negative holdings, fair/failed trade, no resource duplication, shortage price response, full treasury accounting, stable baseline. Test scarcity, abundance, greedy and cooperative populations across seeds.

T04 society/divinity: directed trust, memory decay/cap, hidden event not visible to unrelated citizen, rumor confidence (if implemented), prayer generation dedupe/expiry, healing recipient gratitude, witnessed miracle changes belief, hidden override not public, fear independent of devotion, suggestion refused vs override applied, curse expiry, recorded cause graph acyclic.

T05 commands/UI: invalid target, ambiguous target, out-of-range value, stale revision, large destructive confirmation, preview/cancel, valid drop, command batch atomicity, save/load; all offline. Browser tests new game, movement, follow, camera, inspector, time, god palette, settings, offline gameplay.

T06 scheduler using fake monotonic clock and mock provider: 10,000 simultaneous candidate requests -> bounded queue and no excess calls; maximum one in-flight per endpoint across all request sources; 30/h or configured cap rolling (not calendar hour reset); 60s min interval; 15s/60s duration duty rest math; token reservations; timeout with uncertain server activity; unavailable model; malformed JSON; response after target deletion/world reset; queue dedup/coalescing and priorities, P0 player skips min interval and duty rest but never interrupts an in-flight call or exceeds hourly caps, and background leaves the player reserve free (ADR 0006); pause inference; restart accounting; fast-forward and headless no background burst; no network disabled; no cloud fallback; endpoint same-machine/remote; config validation; secret-free logs. Test dynamic pressure backoff and recovery with mocked telemetry.

T07 QA: run 100 baseline seeds and at least 3 adverse preset families initially; increase to 1000 only if fast. Metrics: population, mortality, food, wealth distribution, trade, happiness, relationship events, prayer fulfillments, belief/fear, event diversity, stuck actions, tick time. Reproducible failing seeds with snapshots and minimal regression tests. Compare held-out seeds before changing balance. Distinguish genuine simulated collapse from software defect. Avoid hardcoded rescue or scripted stories.

## Evidence deliverables

Release notes, test report, known limitations, profiling table with hardware/model, screenshots, actual startup steps, asset license manifest, config examples, seed presets, remaining tasks. Offline release must work even when Ollama cannot run on the test machine; clearly mark any unverified actual local inference path. No fabricated performance claims.
