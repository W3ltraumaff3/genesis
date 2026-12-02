# 0004 - Local-first security and untrusted AI data

- Status: Accepted
- Date: 2026-12-02

## Context

GENESIS is designed to run on a player's own machine, with optional Ollama on localhost, a LAN host or an authenticated remote endpoint. Save files and model prompts are untrusted inputs. Exposing the game or Ollama publicly would turn a local sandbox into a remote attack surface.

## Decision

- Bind loopback by default (`server.host = 127.0.0.1`). `apps/server/src/index.ts` also forces loopback unless `server.allowRemoteAccess` is true.
- Remote game access is explicit: `allowRemoteAccess` or `GENESIS_ALLOW_REMOTE=1` plus `GENESIS_AUTH_TOKEN`. Config loading refuses to start if remote access is enabled without a token. `/api/*` and `/ws` require a bearer token in that mode; `/api/health` stays public.
- Network hardening: CORS is limited to the local Vite origins, CSP and related headers are added to responses, bodies and WebSocket payloads are capped at 1 MiB, and config, command and AI routes are rate-limited per IP.
- Secrets come only from the environment (`GENESIS_AUTH_TOKEN`, `GENESIS_OLLAMA_API_KEY`). They are not returned by the config/status API and are not stored in snapshots or replays.
- Ollama is called only by the backend. The browser never receives the API key and never calls Ollama directly. There is no automatic cloud fallback.
- Save files: names match a restricted pattern, resolved paths must stay inside the save directory, writes are atomic with mode `0600`, file size and count are capped, and JSON is validated by Zod on load.
- LLM input and output are untrusted data. Prompts label player text as untrusted; responses are validated, reduced to whitelisted commands, previewed and confirmed. There is no arbitrary code execution or tool use.
- Docker keeps the loopback default in the image. Compose publishes the port on host loopback and documents that enabling remote access requires a token and a TLS reverse proxy. Unauthenticated Ollama must never be exposed.

## Consequences

- Remote play is intentionally not zero-config.
- A token in a query string can leak through logs; `Authorization: Bearer` is preferred. WebSocket browsers may need the query form because they cannot set arbitrary headers.
- Setting `GENESIS_HOST=0.0.0.0` does not by itself bypass the loopback guard: `allowRemoteAccess` and a token are also required.
- Any new endpoint or file path must reuse the existing auth, validation, rate-limit and size-limit patterns.
