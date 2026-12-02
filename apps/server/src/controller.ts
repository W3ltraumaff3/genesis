import { randomUUID } from 'node:crypto';
import type {
  AiStatus,
  Command,
  CommandResult,
  ReplayFile,
  RuntimeConfig,
  ServerDelta,
  ServerMessage,
  WorldState
} from '@genesis/contracts';
import { hashWorldState } from '@genesis/contracts';
import {
  ReplayRecorder,
  applyCommands,
  createWorld,
  stepWorld
} from '@genesis/simulation';
import type { SaveStore } from './persistence.js';
import { AiService } from './aiService.js';

export interface SocketLike {
  readyState: number;
  send(data: string): void;
  close(code?: number, reason?: string): void;
}

interface ClientState {
  socket: SocketLike;
  characters: Map<string, string>;
  eventId: number;
  terrainVersion: number;
  structuresJson: string;
}

export interface ControllerOptions {
  config: RuntimeConfig;
  ai: AiService;
  saves: SaveStore;
  startLoop?: boolean;
}

const OPEN = 1;

export class GameController {
  state: WorldState;
  speed: number;
  paused: boolean;
  readonly config: RuntimeConfig;
  private readonly ai: AiService;
  private readonly saves: SaveStore;
  private readonly clients = new Map<SocketLike, ClientState>();
  private recorder: ReplayRecorder;
  private timer: NodeJS.Timeout | null = null;
  private lastTickAt = Date.now();
  private accumulator = 0;
  private lastBroadcastAt = 0;
  private lastAiCheckAt = 0;
  private readonly worldId: string;
  private readonly startLoop: boolean;
  private started = false;

  constructor(options: ControllerOptions) {
    this.config = options.config;
    this.ai = options.ai;
    this.saves = options.saves;
    this.startLoop = options.startLoop ?? true;
    this.state = createWorld({
      seed: this.config.world.seed,
      preset: this.config.world.preset,
      population: this.config.world.initialPopulation,
      width: this.config.world.width,
      height: this.config.world.height
    });
    this.speed = this.config.world.speed || 1;
    this.paused = this.speed === 0;
    this.recorder = new ReplayRecorder(hashWorldState(this.state));
    this.worldId = `genesis-${this.state.seed}-${this.state.settlementName.toLowerCase().replace(/\s+/g, '-')}`;
  }

  get worldIdentifier(): string {
    return this.worldId;
  }

  get clientCount(): number {
    return this.clients.size;
  }

  start(): void {
    if (this.started || !this.startLoop) return;
    this.started = true;
    this.lastTickAt = Date.now();
    this.timer = setInterval(() => this.onInterval(), 50);
  }

  stop(): void {
    if (this.timer) clearInterval(this.timer);
    this.timer = null;
    this.started = false;
  }

  setSpeed(speed: number): void {
    const allowed = [0, 1, 2, 5, 20];
    if (!allowed.includes(speed)) return;
    this.speed = speed;
    this.paused = speed === 0;
    this.accumulator = 0;
    this.broadcastNow();
  }

  private onInterval(): void {
    const now = Date.now();
    const elapsed = Math.min(1000, Math.max(0, now - this.lastTickAt));
    this.lastTickAt = now;
    const noClients = this.clients.size === 0;
    const shouldStep =
      !this.paused &&
      this.speed > 0 &&
      !(this.config.server.pauseWhenNoClients && noClients);

    if (!shouldStep) {
      this.accumulator = 0;
      if (now - this.lastBroadcastAt >= 200 && !noClients) this.broadcast();
      return;
    }

    this.accumulator += (elapsed * 5 * this.speed) / 1000;
    let steps = Math.min(200, Math.floor(this.accumulator));
    this.accumulator -= steps;
    while (steps > 0) {
      stepWorld(this.state);
      steps -= 1;
    }

    if (now - this.lastAiCheckAt >= 5000) {
      this.lastAiCheckAt = now;
      this.ai.requestStrategies(this.state, this.speed, this.paused, (command) => {
        const result = this.applyCommandBatch([command], 'ai');
        if (!result.ok) {
          // A stale AI plan is simply dropped; the simulation never waits.
        }
      });
    }

    if (now - this.lastBroadcastAt >= 200) {
      this.broadcast();
    }
  }

  /** Used by tests and headless tools to advance without the wall-clock loop. */
  advanceTicks(ticks: number): void {
    for (let i = 0; i < ticks; i += 1) stepWorld(this.state);
  }

  applyCommandBatch(commands: Command[], source: 'player' | 'ai' | 'system'): CommandResult {
    const prepared = commands.map((command) => ({
      ...command,
      source: command.source === 'ai' ? 'ai' : source
    })) as Command[];
    const result = applyCommands(this.state, prepared);
    if (!result.ok) {
      return { ok: false, revision: this.state.revision, issues: result.issues };
    }
    for (const command of prepared) {
      this.recorder.record(this.state, command);
    }
    this.state = result.state;
    this.broadcastNow();
    return {
      ok: true,
      revision: this.state.revision,
      applied: prepared.length,
      events: result.events,
      message: result.message
    };
  }

  addClient(socket: SocketLike): void {
    const client: ClientState = {
      socket,
      characters: new Map(),
      eventId: this.state.events.at(-1)?.id ?? 0,
      terrainVersion: -1,
      structuresJson: ''
    };
    this.clients.set(socket, client);
    this.send(socket, {
      type: 'hello',
      protocolVersion: 1,
      serverTime: Date.now(),
      worldId: this.worldId,
      speed: this.speed,
      paused: this.paused
    });
    this.sendSnapshot(client);
  }

  removeClient(socket: SocketLike): void {
    this.clients.delete(socket);
  }

  resyncClient(socket: SocketLike): void {
    const client = this.clients.get(socket);
    if (client) this.sendSnapshot(client);
  }

  broadcastNow(): void {
    this.broadcast();
  }

  private send(socket: SocketLike, message: ServerMessage): void {
    if (socket.readyState !== OPEN) return;
    try {
      socket.send(JSON.stringify(message));
    } catch {
      // The socket will be cleaned up on close.
    }
  }

  private sendSnapshot(client: ClientState): void {
    this.send(client.socket, {
      type: 'snapshot',
      revision: this.state.revision,
      state: this.state,
      ai: this.ai.statusOrDisabled(),
      speed: this.speed,
      paused: this.paused
    });
    client.characters.clear();
    for (const character of this.state.characters) {
      client.characters.set(character.id, JSON.stringify(character));
    }
    client.eventId = this.state.events.at(-1)?.id ?? 0;
    client.terrainVersion = this.state.terrainVersion;
    client.structuresJson = JSON.stringify(this.state.structures);
  }

  private broadcast(): void {
    this.lastBroadcastAt = Date.now();
    if (this.clients.size === 0) return;
    const aiStatus: AiStatus = this.ai.statusOrDisabled();
    const characterIds = new Set(this.state.characters.map((character) => character.id));
    const currentStructuresJson = JSON.stringify(this.state.structures);
    for (const [socket, client] of this.clients) {
      if (socket.readyState !== OPEN) {
        this.clients.delete(socket);
        continue;
      }
      const changed: WorldState['characters'] = [];
      for (const character of this.state.characters) {
        const json = JSON.stringify(character);
        if (client.characters.get(character.id) !== json) {
          changed.push(character);
          client.characters.set(character.id, json);
        }
      }
      const removed: string[] = [];
      for (const id of client.characters.keys()) {
        if (!characterIds.has(id)) {
          removed.push(id);
          client.characters.delete(id);
        }
      }
      const newEvents = this.state.events.filter((event) => event.id > client.eventId);
      if (newEvents.length > 0) client.eventId = newEvents[newEvents.length - 1].id;
      const structuresChanged = currentStructuresJson !== client.structuresJson;
      client.structuresJson = currentStructuresJson;
      let terrain: ServerDelta['terrain'] = null;
      if (client.terrainVersion !== this.state.terrainVersion) {
        client.terrainVersion = this.state.terrainVersion;
        terrain = {
          version: this.state.terrainVersion,
          width: this.state.width,
          height: this.state.height,
          tiles: this.state.terrain
        };
      }
      const delta: ServerDelta = {
        type: 'delta',
        revision: this.state.revision,
        tick: this.state.tick,
        population: this.state.characters.length,
        speed: this.speed,
        paused: this.paused,
        characters: changed,
        removedCharacterIds: removed,
        structures: structuresChanged ? this.state.structures : null,
        market: this.state.market,
        treasury: this.state.treasury,
        weather: this.state.weather,
        policy: this.state.policy,
        fires: this.state.fires,
        effects: this.state.effects,
        prayers: this.state.prayers,
        events: newEvents,
        terrain,
        ai: aiStatus
      };
      this.send(socket, delta);
    }
  }

  snapshot(): { revision: number; state: WorldState; ai: AiStatus; speed: number; paused: boolean } {
    return {
      revision: this.state.revision,
      state: this.state,
      ai: this.ai.statusOrDisabled(),
      speed: this.speed,
      paused: this.paused
    };
  }

  async save(name: string, label?: string): Promise<Awaited<ReturnType<SaveStore['saveWorld']>>> {
    return this.saves.saveWorld(name, this.state, label);
  }

  async load(name: string): Promise<void> {
    const snapshot = await this.saves.load(name);
    this.state = snapshot.state;
    this.recorder = new ReplayRecorder(hashWorldState(this.state));
    this.ai.resetStrategyCooldowns();
    this.accumulator = 0;
    this.broadcastNow();
    for (const client of this.clients.values()) this.sendSnapshot(client);
  }

  newWorld(seed?: number, preset?: string): void {
    this.state = createWorld({
      seed: seed ?? this.config.world.seed,
      preset: preset ?? this.config.world.preset,
      population: this.config.world.initialPopulation,
      width: this.config.world.width,
      height: this.config.world.height
    });
    this.recorder = new ReplayRecorder(hashWorldState(this.state));
    this.ai.resetStrategyCooldowns();
    this.accumulator = 0;
    this.broadcastNow();
    for (const client of this.clients.values()) this.sendSnapshot(client);
  }

  replayFile(): ReplayFile {
    return this.recorder.toFile(this.state, {
      preset: this.config.world.preset,
      population: this.config.world.initialPopulation,
      width: this.state.width,
      height: this.state.height
    });
  }

  updateConfig(config: RuntimeConfig): void {
    Object.assign(this.config, config);
    this.ai.configure(config.ai, this.ai.apiKeyValue);
  }

  aiStatus(): AiStatus {
    return this.ai.statusOrDisabled();
  }

  createProposalId(): string {
    return randomUUID();
  }
}
