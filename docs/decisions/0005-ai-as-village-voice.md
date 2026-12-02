# 0005 - AI as the village's voice, disclosed in setup

- Status: Accepted
- Date: 2026-12-02

## Context

Optional local reasoning makes the world feel alive: private thoughts, dreams, long-term intentions, the valley oracle, chronicles and dialogue. Technical labels in the middle of play ("local model", "offline translator") break immersion and make the village feel like a chatbot. At the same time, players must know when AI is involved, be able to configure it, and never be tricked into believing model output is simulation truth or a hidden state change.

## Decision

- Presentation is diegetic. In-world surfaces show "The valley's whisper", private thoughts, intentions and a chronicle told from public events. They do not display provider names, model names, token counts or "AI/offline" badges.
- Disclosure is explicit where it belongs: Settings → Local AI, Settings → About, `README.md`, `docs/SETUP.md`, `SECURITY.md`, `docs/05_LOCAL_AI.md` and this ADR. They state that a configured local model may shape thoughts, suggestions, chronicles and dialogue, and that deterministic fallbacks are used when it is unavailable.
- The player configures the model server (provider, protocol, host, port, model discovery, consented download) and can pause inference.
- AI output is untrusted data. It cannot call tools or mutate state. Suggestions become console text; commands are still previewed, validated and confirmed. Deterministic fallbacks always exist.
- No hidden AI-only effects: if the model is disabled, the same surfaces still work with generated deterministic text.

## Consequences

- The game keeps a coherent voice without a technical HUD.
- A player who wants to know how a line was produced can read Settings/About/docs; a player who wants immersion is not interrupted.
- Provider/model changes remain a setup concern, never a mid-game surprise.
