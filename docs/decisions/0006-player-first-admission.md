# 0006 - Player-first AI admission

- Status: Accepted
- Date: 2026-12-03
- Amends: [0003](0003-bounded-ai-scheduler.md)

## Context

With a fast same-machine model (qwen3.5 9B Q4 answers a dialogue line in about 1 second on an RX 9070 XT), the waiting time a player saw when chatting with a villager came almost entirely from background pacing: a 60 second minimum start interval and a duty rest of `duration * (1 / fraction - 1)` applied to every request, including player dialogue. The product owner asked that the player's own actions never wait on those cool-downs, while a request already running must not be interrupted.

## Decision

- Player requests (priority 0: dialogue, god console, natural-language commands) sit at the head of the queue and **skip the minimum start interval, duty rest and duty window**.
- They **never interrupt** an in-flight request; they start as soon as the endpoint is free.
- Hard limits still apply to them: pause, circuit breaker, single in-flight call, request timeout, per-request token bounds, rolling-hour start cap and rolling-hour token budget.
- Background work may use only `1 - playerReserveFraction` (default 0.2) of the hourly start and token caps, so player requests always have headroom.
- A new `sameMachinePlayerFirst` profile gives generous headroom for a fast local model: queue 40 (5 reserved for the player), 240 starts and 600,000 tokens per rolling hour, 35% duty target, 5 second background start interval, 8k context, 30 minute keep-alive.

## Consequences

- Player wait time is bounded by the remaining time of at most one in-flight background request (typically 1-7 seconds with a 9B model) plus the player's own generation time.
- Player requests count toward duty accounting, so heavy chatting delays background work rather than the other way round.
- A burst of player requests can still hit the hourly caps; then the player gets explicit busy feedback, never a fake answer.
