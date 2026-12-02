# Security Policy

## Supported versions

| Version | Supported |
| --- | --- |
| 0.1.x | Yes |
| earlier | No |

GENESIS is pre-1.0 software. Only the latest 0.1.x release receives security fixes.

## Reporting a vulnerability

Do not open a public issue for a security vulnerability.

Report privately through GitHub Security Advisories:

https://github.com/W3ltraumaff3/genesis/security/advisories/new

Please include:

- the affected version or commit,
- the configuration relevant to the issue (redact tokens, API keys and save data),
- reproduction steps or a minimal proof of concept,
- the impact you believe it has,
- any suggested fix or mitigation.

Do not include real secrets in the report. If you believe a token was exposed, revoke or rotate it first.

## Scope

In scope:

- The local Fastify HTTP/WebSocket server, including authentication when `server.allowRemoteAccess` is enabled, rate limits, CORS and browser security headers.
- Handling of `GENESIS_AUTH_TOKEN` and `GENESIS_OLLAMA_API_KEY`.
- The configured Ollama endpoint, including endpoint handling and credential forwarding from the backend.
- Save files: name and path handling, size limits, JSON parsing, atomic writes and file permissions.
- Untrusted model output and prompt injection through the natural-language god console, dialogue or strategy requests.
- Secrets accidentally exposed by the API, snapshots, replays or logs.

Out of scope:

- Vulnerabilities in Ollama, Node.js, Fastify, Babylon.js or other dependencies. Report those upstream; GENESIS will update affected dependencies.
- Attacks that require control of the player's operating system, browser profile, Docker daemon or local files.
- Deliberate denial of service by the local operator, or unauthenticated public exposure chosen by the operator against the guidance below.
- Social engineering and issues in third-party services or models.

## AI and prompt injection

Model output and all in-world text are treated as untrusted data, not instructions.

- Prompts explicitly label player text as untrusted.
- Model responses are parsed as JSON and validated with Zod schemas.
- A model cannot execute code, call tools or mutate the world directly.
- Natural-language actions become whitelisted commands that are previewed and require explicit confirmation. The server revalidates the batch and rejects stale proposals.
- Invalid, malformed or unavailable model output falls back to the deterministic offline translator.
- No cloud provider is used as an automatic fallback.

A successful prompt injection can still produce a misleading or unwanted proposal. That is a content and UX problem, not arbitrary code execution. Report cases that bypass validation, confirmation or the AI scheduler as security issues.

## Safe defaults

- The server binds to `127.0.0.1` by default. Remote access is opt-in (`server.allowRemoteAccess` or `GENESIS_ALLOW_REMOTE=1`) and refuses to start without `GENESIS_AUTH_TOKEN` in that mode.
- There is no automatic cloud AI fallback. `cloudFallback` is schema-locked to `false`.
- Secrets come only from the environment. They are not part of the world state, saves, replays, application logs or the config/status API.
- Ollama credentials stay in the backend; the browser does not call Ollama directly.
- Save writes are atomic, restricted to the save directory, size-limited and created with mode `0600`.
- Request bodies and WebSocket payloads are capped at 1 MiB, and config, command and AI endpoints are rate-limited.

If you expose GENESIS beyond loopback, use a long random bearer token, a TLS-terminating reverse proxy and firewall rules. Never expose an unauthenticated Ollama endpoint to the internet.

## Response expectations

This is a best-effort, single-maintainer project. We aim to acknowledge a report within 7 days and will share a remediation plan or a reasoned decision as soon as practical. Timelines depend on severity and reproducibility.

We will coordinate disclosure through the advisory and credit reporters who ask to be credited. Please allow time for a fix before public disclosure.
