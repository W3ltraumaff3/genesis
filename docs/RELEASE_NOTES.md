# GENESIS 0.1.0 — release evidence

**Date:** 2026-12-02 · **Commit:** see the tagged release · **Status:** playable vertical slice

This document records what was actually run while preparing the first release. It is not a promise that every provider, GPU or OS combination works. Unverified paths are named.

## Verified environment

| | |
|---|---|
| OS | Windows 11 Pro 10.0.26200 |
| Node / npm | 22.23.1 / 10.9.8 |
| Browser tests | Playwright 1.65.2, Chromium headless, software rendering (SwiftShader) |
| Simulation | Same TypeScript engine used by server, browser and CLI |
| Ollama | 0.40.19, same machine and a trusted LAN host (96 GB VRAM class) |
| Models | `qwen3.8:27b-mtp-q4_K_M` (remote and default), `qwen3.5:4b-q4_K_M` (same-machine smoke) |
| Docker | Docker 29.9.2 CLI present; **daemon unavailable**, image not built locally |

## Commands and results

| Command | Result |
|---|---|
| `npm run lint` | Pass |
| `npm audit --omit=dev --audit-level=high` | **0 vulnerabilities** (Zod upgraded to 4.6.7 for GHSA-mrhx-c7xc-m3w5) |
| `npm run typecheck` | Pass |
| `npm test` | **39 passed** in 3 files (~4.6 s) |
| `npm run build` | Pass; main minified chunk ~6.49 MB (~1.46 MB gzip), Vite size warning only |
| `npm run test:e2e` | **10 passed** (~2.4 min), headless Chromium software rendering |
| `npm run benchmark -- --seeds 10 --days 30` | 27.0 s; **0 invariant failures** |
| `npm run sim -- --days 30 --seed 42` | 6.48 s; **0 invariants**; hash `9920e9cb070e8e14` |

### Benchmark aggregate (10 seeds × 30 days, `new-beginnings`, 30 people)

```
population 30.0   health 99.34   hunger 87.07   happiness 95.22
food 21775.7      marketFood 533.1   money 12034.6
belief 42.6       fear 2.69      open prayers 0.9
invariant failures: none
```

The food total includes private inventories; the market stock is the separate `marketFood` figure. These are CPU headless numbers, not frame rates.

### Browser tests (all passed)

Village load and time advance; selecting a villager and reading their reasoning; rain changing weather with visible feedback; god console preview and confirmation; settings; divine-hand move; valley oracle → console; private thought; chronicle from public events; causal chronicle detail.

Screenshots were captured from the real browser build at 1600×1000:

- `docs/screenshots/01-village-day.png`
- `docs/screenshots/02-inspector.png`
- `docs/screenshots/03-rain.png`
- `docs/screenshots/04-night.png`
- `docs/screenshots/05-fire.png`
- `docs/screenshots/06-ai-settings.png`

The browser tests run on software rendering; the reported 5 fps in this environment is **not** representative of a GPU.

## Live local AI verification

All requests passed through the single scheduler with the `remoteBalanced` profile (one in-flight, 30 starts/hour, 100k tokens/hour, 20% duty, 60 s minimum interval).

| Path | Result |
|---|---|
| `POST /api/ai/test` (LAN Ollama) | Healthy, 35 ms, 17 models listed |
| `POST /api/ai/nl` — “the harvest is failing, bring rain but do not hurt anyone” | `source: ai`; validated `setWeather rain` proposal; ~9.2 s cold, ~3.3 s warm |
| `POST /api/ai/oracle` | `source: ai`; three grounded, named suggestions with risk levels, naturalized for the console (~13.5 s) |
| `POST /api/ai/inner-voice` | `source: ai`; one private, grounded thought in ~3.4 s |
| `POST /api/ai/chronicle` | `source: ai`; chronicle from public events with evidence IDs, ~4.5 s |
| Same-machine Ollama, `qwen3.5:4b-q4_K_M` | `source: ai` after switching to structured JSON output; correctly refused an ambiguous “sickest villager” target rather than guessing |
| llama.cpp / OpenAI-compatible | Adapter protocol **unit test passes** (`/v1/models`, `/v1/chat/completions`, usage parsing). The supplied LAN port `1234` was closed during testing; no live llama.cpp run is claimed. |

Structured outputs (`format` JSON schema for Ollama) plus Zod revalidation are used for NL intents, strategy, oracle, chronicle and inner voice. Invalid or empty responses fall back to deterministic in-world text; the UI never presents a fake model answer.

The remote host’s address is intentionally omitted from this report. Configure it in Settings → Local AI or `.env`.

## Security checks exercised

- Remote-mode auth: unauthenticated `/api/state` → 401; correct bearer token → 200; health remains public.
- Command batches are atomic; invalid drops, out-of-bounds edits and unknown targets leave state untouched (unit tests).
- Save-name traversal rejected; save round-trip verified; schema validation on load.
- No secrets returned by `/api/config` or `/api/state`; CSP and security headers asserted in server tests.
- The AI never executes tools; model output is validated, previewed and confirmed.

## Known gaps at this release

- P1/P2 design scope is not implemented (politics, factions, rumors, births/deaths, seasons, multiple settlements, terraforming, modding, creature).
- No representative GPU performance measurement; no claim of 60 fps on any hardware.
- No 365-day endurance run; evidence covers 10-day invariant tests and 30-day runs.
- The Docker image was not built because the local Docker daemon was unavailable. The Dockerfile and Compose configuration are otherwise ready for CI/release.
- GitHub Actions workflows are prepared in the local `ci-workflows` branch. At release preparation the local GitHub token lacked the `workflow` scope, so they were not pushed and have not run. After `gh auth refresh -h github.com -s workflow`, run `git push origin ci-workflows:main`; status must then be read from the Actions tab.
- The llama.cpp live endpoint was unavailable; only its protocol adapter is tested.
- No paid cloud provider is used or configured.
