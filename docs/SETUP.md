# GENESIS setup

GENESIS is local-first. The full simulation and UI run without a model server; AI is optional and disabled by default. If enabled, it is the village's private voice (dialogues, thoughts, the oracle, chronicles and long-term intentions) and **never changes state without a validated, player-confirmed command**.

## Prerequisites

- Node.js **22.12+** and npm 10 (see `.nvmrc`).
- A WebGL 2 browser.
- Optional: Ollama (same machine or a trusted LAN host).
- Optional: a llama.cpp / OpenAI-compatible server.
- Optional: Docker and Docker Compose.

## Install and run

```bash
npm install
npm run dev
```

- Server: <http://127.0.0.1:3000>
- Vite client: <http://127.0.0.1:5173> (proxies `/api` and `/ws` to the server)

The server resolves `config/`, `data/saves` and `apps/web/dist` from the **repository root**, independent of npm's workspace working directory.

Production:

```bash
npm run build
npm start
```

Open <http://127.0.0.1:3000>. `npm start` works from the repository root or through npm workspaces.

Pure browser/offline mode: open the built client with `?mode=solo` (the GitHub Pages demo always does this). The same TypeScript engine runs in the tab; no server or network is required.

## Configuration

Resolution order:

1. `.env` in the repository root (loaded by the server; real environment variables win).
2. `GENESIS_CONFIG` path, if set and present.
3. `config/genesis.json`.
4. Built-in defaults.

Configuration is validated with Zod (`runtimeConfigSchema`). Invalid values stop startup. Secrets are never returned by the API, written to saves/replays, or logged.

### Environment variables

| Variable | Effect |
|---|---|
| `GENESIS_CONFIG` | Alternative config file path. |
| `GENESIS_HOST` / `GENESIS_PORT` | Server bind override. Default `127.0.0.1:3000`. |
| `GENESIS_ALLOW_REMOTE` | `1`/`true` enables token-protected remote mode. |
| `GENESIS_AUTH_TOKEN` | Bearer token required for API/WebSocket when remote mode is on. |
| `GENESIS_AI_ENABLED` | `1`/`true` enables the configured provider. |
| `GENESIS_AI_PROVIDER` | `ollama` (default), `llamacpp`, `mock`, `disabled`. |
| `GENESIS_AI_PROFILE` | `sameMachineEco`, `sameMachineBalanced`, `remoteBalanced`, `dedicatedIntensive`. |
| `GENESIS_OLLAMA_ENDPOINT` | Model server base URL, e.g. `http://127.0.0.1:11434` or `http://192.168.1.50:1234/v1`. |
| `GENESIS_OLLAMA_MODEL` | Model name. Default `qwen3.8:27b-mtp-q4_K_M`. |
| `GENESIS_OLLAMA_API_KEY` | Optional bearer token for an authenticated remote endpoint/proxy. Backend only. |
| `GENESIS_DEBUG_AI` | `1` logs sanitized AI parse/request failures to the server console. |

Example `.env` (never commit it):

```dotenv
GENESIS_AI_ENABLED=1
GENESIS_AI_PROVIDER=ollama
GENESIS_AI_PROFILE=remoteBalanced
GENESIS_OLLAMA_ENDPOINT=http://192.168.1.50:11434
GENESIS_OLLAMA_MODEL=qwen3.8:27b-mtp-q4_K_M
```

## Local AI in the UI

Open **Settings → Local AI**. The server must be running (browser-only worlds have no inference access).

1. Choose **Provider** (Ollama or llama.cpp / OpenAI-compatible).
2. Set **Protocol**, **Server host** and **Port**. The endpoint preview updates. Typical ports: Ollama `11434`, llama.cpp `1234`.
3. Press **Fetch models** to list what the server actually has. The model field is a filterable input with those suggestions.
4. Keep the default **qwen3.8:27b-mtp-q4_K_M** or choose another installed model.
5. **Test connection** first. **Install model** asks for confirmation and downloads the selected model through Ollama (`/api/pull`); automatic downloads never happen. llama.cpp models must be provided by that server.
6. **Apply AI settings** saves the configuration to the running server. **Pause AI** stops new inference immediately while the simulation continues.

The model is exposed to the player here and in Settings → About. In-game, its output is presented as the village's own voice, but it is disclosed: it may shape private thoughts, the valley oracle, chronicles and dialogue. It cannot mutate the world.

### Ollama same machine

```bash
ollama serve
ollama pull qwen3.8:27b-mtp-q4_K_M
```

Then use `http://127.0.0.1:11434`, port `11434`. If the model is already present, Fetch models shows it. Same-machine defaults deliberately throttle inference (eco/balanced profiles) so rendering and model residency can share the machine.

### Remote Ollama on a trusted LAN

Set host/port to the LAN machine and keep the port firewalled to your LAN or VPN. Never expose an unauthenticated Ollama to the internet. If an authenticating proxy is used, set `GENESIS_OLLAMA_API_KEY` in the server environment; it is never sent to the browser.

### llama.cpp / OpenAI-compatible

Run the server with its OpenAI-compatible API (for example `--host 0.0.0.0 --port 1234`), then choose provider `llama.cpp` and endpoint `http://host:1234` (the adapter appends `/v1`). Fetch models uses `/v1/models`; inference uses `/v1/chat/completions`. Pulling is only supported for Ollama.

### Scheduler and caps

Every request — player dialogue, god console, oracle, private thoughts, chronicles and background strategy — passes through **one scheduler per endpoint**:

- one in-flight request, bounded queue, reserved player slots, dedupe/coalescing;
- real-time background expiry and timeouts with endpoint quarantine;
- rolling-hour starts and token budgets, minimum start interval and duty rest;
- player-first admission: your dialogue and commands go to the head of the queue and skip the background pacing, but wait for an in-flight request and stay within the hourly caps (background leaves `playerReserveFraction` free);
- profiles `sameMachineEco`, `sameMachineBalanced`, `sameMachinePlayerFirst` (generous same-machine headroom for a fast local model), `remoteBalanced`, `dedicatedIntensive`;
- explicit pause, full telemetry, and **no cloud fallback**.

If a model answers with malformed JSON or an empty response, the game falls back to deterministic in-world text. Nothing is faked as a model answer.

## Remote game access

Keep the default loopback bind. If you must use another device:

```dotenv
GENESIS_ALLOW_REMOTE=1
GENESIS_AUTH_TOKEN=<long random value>
```

Open `http://host:3000/?token=<token>` once; the client remembers it for the tab and sends it on REST and WebSocket calls. `/api/health` is public; every other API route requires the bearer token. Put TLS in front for anything beyond a trusted LAN. The Docker Compose file shows the same pattern; do not publish an unauthenticated instance.

## Saves, replay and headless runs

- Saves live in `data/saves` on the server (browser `localStorage` in solo mode), are schema-validated, written atomically with mode `0600`, and capped by count/size.
- Replay: **Settings → World & saves → Download replay**. Verify with:

```bash
npm run sim -- --replay path/to/genesis-replay.json
```

- Headless simulation:

```bash
npm run sim -- --days 30 --seed 42 --preset new-beginnings
npm run benchmark -- --seeds 20 --days 30 --preset last-harvest --json --out report.json
```

These runners never call a model.

## Tests

```bash
npm run lint
npm run typecheck
npm test
npm run build
npm run test:e2e   # builds first; Playwright launches the preview server
npm run verify     # lint + typecheck + unit + build
```

## Docker

```bash
docker build -t genesis .
docker compose up --build
```

Compose publishes to host loopback only and requires `GENESIS_AUTH_TOKEN` for the container path (remote mode is enabled inside the container so the published port is reachable). Open the printed URL with `?token=...`. Mount `./data` for saves. For host Ollama, `host.docker.internal` is mapped via `extra_hosts` on Linux; a remote LAN endpoint is usually simpler.

## Troubleshooting

- **401 on every API call**: remote mode is enabled; open the URL with `?token=...`.
- **Model not found**: Fetch models and pick an installed tag, or press Install model for Ollama.
- **AI stays unreachable**: check host/port and firewall; a failed request quarantines the endpoint briefly, so pause/resume or wait for the circuit to close.
- **Queue busy**: player requests are prioritized, but one slow local model still serializes inference. The simulation never waits for it.
- **No inference in the Pages demo**: expected; it is a browser-only build.
