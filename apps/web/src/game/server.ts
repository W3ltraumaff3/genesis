import type {
  AiStatus,
  Command,
  CommandResult,
  RuntimeConfig,
  WorldState
} from '@genesis/contracts';
import { defaultAiStatus, serverMessageSchema } from '@genesis/contracts';
import { authHeaders, authenticatedWebSocketUrl } from './auth.js';
import type {
  ChronicleResult,
  DialogueResult,
  GameAdapter,
  InnerVoiceResult,
  NlResult,
  OracleResult,
  SaveMetaView
} from './types.js';

export function mergeDelta(state: WorldState, delta: import('@genesis/contracts').ServerDelta): WorldState {
  if (delta.revision < state.revision) return state;
  const characters = state.characters.slice();
  const index = new Map(characters.map((character, position) => [character.id, position]));
  for (const character of delta.characters) {
    const position = index.get(character.id);
    if (position === undefined) {
      index.set(character.id, characters.length);
      characters.push(character);
    } else {
      characters[position] = character;
    }
  }
  const removed = new Set(delta.removedCharacterIds);
  const nextCharacters = removed.size > 0 ? characters.filter((character) => !removed.has(character.id)) : characters;
  const events = delta.events.length > 0 ? [...state.events, ...delta.events].slice(-600) : state.events;
  return {
    ...state,
    revision: delta.revision,
    tick: delta.tick,
    characters: nextCharacters,
    structures: delta.structures ?? state.structures,
    terrain: delta.terrain ? delta.terrain.tiles : state.terrain,
    terrainVersion: delta.terrain ? delta.terrain.version : state.terrainVersion,
    market: delta.market,
    treasury: delta.treasury,
    weather: delta.weather,
    policy: delta.policy,
    fires: delta.fires,
    effects: delta.effects,
    prayers: delta.prayers,
    events,
    width: delta.terrain ? delta.terrain.width : state.width,
    height: delta.terrain ? delta.terrain.height : state.height
  };
}

async function jsonFetch<T>(url: string, init?: RequestInit): Promise<T> {
  const response = await fetch(url, {
    ...init,
    headers: {
      'content-type': 'application/json',
      ...authHeaders(),
      ...(init?.headers ?? {})
    }
  });
  if (!response.ok) {
    let message = `HTTP ${response.status}`;
    try {
      const body = (await response.json()) as { message?: string; error?: string };
      message = body.message ?? body.error ?? message;
    } catch {
      // ignore
    }
    throw new Error(message);
  }
  return (await response.json()) as T;
}

function failure(message: string, revision: number): CommandResult {
  return {
    ok: false,
    revision,
    issues: [{ commandId: '', index: 0, code: 'client', message: message.slice(0, 200) }]
  };
}

/**
 * Talks to the authoritative Fastify server over REST for commands and a
 * WebSocket for snapshots/deltas. Falls back to the offline engine if the
 * server is not reachable.
 */
export class ServerAdapter implements GameAdapter {
  readonly mode = 'server' as const;
  private state: WorldState;
  private ai: AiStatus = defaultAiStatus();
  private speed = 1;
  private paused = false;
  private socket: WebSocket | null = null;
  private reconnectTimer: number | null = null;
  private readonly listeners = new Set<() => void>();
  private disposed = false;
  private configCache: RuntimeConfig | null = null;

  private constructor(state: WorldState) {
    this.state = state;
  }

  static async create(): Promise<ServerAdapter> {
    const snapshot = await jsonFetch<{
      state: WorldState;
      ai: AiStatus;
      speed: number;
      paused: boolean;
    }>('/api/state', { signal: AbortSignal.timeout(2500) });
    const adapter = new ServerAdapter(snapshot.state);
    adapter.ai = snapshot.ai;
    adapter.speed = snapshot.speed;
    adapter.paused = snapshot.paused;
    adapter.connect();
    return adapter;
  }

  private connect(): void {
    if (this.disposed) return;
    const url = authenticatedWebSocketUrl('/ws');
    try {
      const socket = new WebSocket(url);
      this.socket = socket;
      socket.addEventListener('open', () => this.emit());
      socket.addEventListener('message', (event) => this.handleMessage(String(event.data)));
      socket.addEventListener('close', () => {
        this.socket = null;
        this.emit();
        this.scheduleReconnect();
      });
      socket.addEventListener('error', () => {
        socket.close();
      });
    } catch {
      this.scheduleReconnect();
    }
  }

  private scheduleReconnect(): void {
    if (this.disposed || this.reconnectTimer !== null) return;
    this.reconnectTimer = window.setTimeout(() => {
      this.reconnectTimer = null;
      this.connect();
    }, 3000);
  }

  private handleMessage(raw: string): void {
    let parsedJson: unknown;
    try {
      parsedJson = JSON.parse(raw);
    } catch {
      return;
    }
    const parsed = serverMessageSchema.safeParse(parsedJson);
    if (!parsed.success) return;
    const message = parsed.data;
    if (message.type === 'snapshot') {
      this.state = message.state;
      this.ai = message.ai;
      this.speed = message.speed;
      this.paused = message.paused;
      this.emit();
    } else if (message.type === 'delta') {
      this.state = mergeDelta(this.state, message);
      this.ai = message.ai;
      this.speed = message.speed;
      this.paused = message.paused;
      this.emit();
    } else if (message.type === 'aiStatus') {
      this.ai = message.ai;
      this.emit();
    }
  }

  private emit(): void {
    for (const listener of this.listeners) listener();
  }

  getState(): WorldState {
    return this.state;
  }

  getAi(): AiStatus {
    return this.ai;
  }

  getSpeed(): number {
    return this.speed;
  }

  isPaused(): boolean {
    return this.paused;
  }

  isConnected(): boolean {
    return this.socket?.readyState === WebSocket.OPEN;
  }

  async setSpeed(speed: number): Promise<void> {
    this.speed = speed;
    this.paused = speed === 0;
    this.emit();
    try {
      await jsonFetch('/api/speed', { method: 'POST', body: JSON.stringify({ speed }) });
    } catch {
      // The UI keeps its optimistic value; the next delta corrects it.
    }
  }

  async apply(commands: Command[]): Promise<CommandResult> {
    try {
      const result = await jsonFetch<CommandResult>('/api/commands', {
        method: 'POST',
        body: JSON.stringify({ commands })
      });
      await this.refresh();
      return result;
    } catch (error) {
      return failure(error instanceof Error ? error.message : 'Could not reach the server.', this.state.revision);
    }
  }

  async refresh(): Promise<void> {
    try {
      const snapshot = await jsonFetch<{
        state: WorldState;
        ai: AiStatus;
        speed: number;
        paused: boolean;
      }>('/api/state');
      this.state = snapshot.state;
      this.ai = snapshot.ai;
      this.speed = snapshot.speed;
      this.paused = snapshot.paused;
      this.emit();
    } catch {
      // WebSocket deltas will catch up.
    }
  }

  async save(name: string, label?: string): Promise<void> {
    await jsonFetch('/api/saves', { method: 'POST', body: JSON.stringify({ name, label }) });
  }

  async listSaves(): Promise<SaveMetaView[]> {
    const data = await jsonFetch<{ saves: SaveMetaView[] }>('/api/saves');
    return data.saves;
  }

  async load(name: string): Promise<void> {
    const data = await jsonFetch<{
      snapshot: { state: WorldState; ai: AiStatus; speed: number; paused: boolean };
    }>(`/api/saves/${encodeURIComponent(name)}/load`, { method: 'POST', body: '{}' });
    this.state = data.snapshot.state;
    this.ai = data.snapshot.ai;
    this.speed = data.snapshot.speed;
    this.paused = data.snapshot.paused;
    this.emit();
  }

  async deleteSave(name: string): Promise<void> {
    await jsonFetch(`/api/saves/${encodeURIComponent(name)}`, { method: 'DELETE' });
  }

  async newWorld(seed?: number, preset?: string): Promise<void> {
    const data = await jsonFetch<{
      snapshot: { state: WorldState; ai: AiStatus; speed: number; paused: boolean };
    }>('/api/world/new', {
      method: 'POST',
      body: JSON.stringify({ seed, preset })
    });
    this.state = data.snapshot.state;
    this.ai = data.snapshot.ai;
    this.speed = data.snapshot.speed;
    this.paused = data.snapshot.paused;
    this.emit();
  }

  async nl(text: string): Promise<NlResult> {
    return jsonFetch<NlResult>('/api/ai/nl', {
      method: 'POST',
      body: JSON.stringify({ text })
    });
  }

  async confirmNl(token: string): Promise<CommandResult> {
    try {
      const result = await jsonFetch<CommandResult>('/api/ai/confirm', {
        method: 'POST',
        body: JSON.stringify({ token })
      });
      await this.refresh();
      return result;
    } catch (error) {
      return failure(error instanceof Error ? error.message : 'Could not confirm.', this.state.revision);
    }
  }

  async dialogue(characterId: string, question: string): Promise<DialogueResult> {
    return jsonFetch<DialogueResult>('/api/ai/dialogue', {
      method: 'POST',
      body: JSON.stringify({ characterId, question })
    });
  }

  async innerVoice(characterId: string): Promise<InnerVoiceResult> {
    return jsonFetch<InnerVoiceResult>('/api/ai/inner-voice', {
      method: 'POST',
      body: JSON.stringify({ characterId })
    });
  }

  async oracle(focus: string): Promise<OracleResult> {
    return jsonFetch<OracleResult>('/api/ai/oracle', {
      method: 'POST',
      body: JSON.stringify({ focus })
    });
  }

  async chronicle(): Promise<ChronicleResult> {
    return jsonFetch<ChronicleResult>('/api/ai/chronicle', {
      method: 'POST',
      body: '{}'
    });
  }

  async setAiPaused(paused: boolean): Promise<void> {
    const data = await jsonFetch<{ ok: boolean; status: AiStatus }>('/api/ai/pause', {
      method: 'POST',
      body: JSON.stringify({ paused })
    });
    this.ai = data.status ?? this.ai;
    this.emit();
  }

  async getConfig(): Promise<RuntimeConfig> {
    if (this.configCache) return this.configCache;
    const data = await jsonFetch<{ config: RuntimeConfig }>('/api/config');
    this.configCache = data.config;
    return data.config;
  }

  async saveConfig(config: RuntimeConfig): Promise<void> {
    await jsonFetch('/api/config', { method: 'PUT', body: JSON.stringify(config) });
    this.configCache = config;
    await this.refresh();
  }

  onUpdate(listener: () => void): () => void {
    this.listeners.add(listener);
    return () => this.listeners.delete(listener);
  }

  dispose(): void {
    this.disposed = true;
    if (this.reconnectTimer !== null) window.clearTimeout(this.reconnectTimer);
    this.socket?.close();
    this.listeners.clear();
  }
}
