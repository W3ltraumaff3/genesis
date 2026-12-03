# 0003 - Bounded, single-path AI scheduler

- Status: Accepted, amended by [0006](0006-player-first-admission.md)
- Date: 2026-12-02

## Context

Ollama may share CPU, GPU and memory with rendering on the same machine. AI is optional and must never stall the simulation. A model response is untrusted input and must not mutate state directly. There is no cloud fallback.

## Decision

- `AiService` owns one `AiScheduler` and one provider (`ollama`, `mock` or `disabled`) per server process. Dialogue, natural-language commands, strategy and diagnostics all submit through it.
- Admission controls: one in-flight request, a bounded queue (`maxQueue`, default 10), reserved player slots, stable priority/FIFO order, dedupe and coalescing by world + purpose + subject, and short background expiry.
- Real-time budgets: minimum start interval, rolling-hour start cap, rolling-hour token cap, and duty rest of `duration * (1 / fraction - 1)`. The duty target is an admission heuristic, not a hardware power limit.
- Failures open a circuit breaker (60 seconds, or 120 seconds after a timeout) and surface an error. There is no retry storm.
- Player pause stops new starts immediately.
- Prompt output is parsed as JSON, validated with Zod, and reduced to whitelisted intents or `setPlan` commands. Natural-language commands are previewed, bound to a confirmation token and the state revision, and revalidated on confirm.
- If the provider is unavailable or returns invalid output, the deterministic offline translator or dialogue fallback is used.
- `cloudFallback` is schema-locked to `false`.

## Consequences

- Throughput is intentionally modest. The default eco profile allows 12 starts per rolling hour, a 10% duty target and 24,000 tokens per rolling hour.
- A slow model delays only queued AI work, never simulation ticks.
- Model output cannot execute code or call tools. A bad response can only be rejected, ignored or proposed for confirmation.
- Scheduler timing uses an injectable clock so tests are deterministic; the game tick clock is separate.
- Raising caps is a configuration change, not a code shortcut. Every new provider or feature must use the same scheduler.
