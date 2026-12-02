import type {
  AiStatus,
  Command,
  CommandIssue,
  CommandResult,
  WorldState
} from '@genesis/contracts';
import { defaultAiStatus } from '@genesis/contracts';
import { mapIntents, translateLocally } from '@genesis/ai';
import {
  applyCommands,
  createSnapshot,
  createWorld,
  parseSnapshotJson,
  previewCommands,
  serializeSnapshot,
  stepWorld
} from '@genesis/simulation';
import type {
  ChronicleResult,
  DialogueResult,
  GameAdapter,
  NlResult,
  OracleResult,
  SaveMetaView
} from './types.js';
import { offlineChronicle, offlineInnerVoice, offlineOracle } from './offlineOracle.js';

const SAVE_PREFIX = 'genesis.save.';
const BASE_TICKS_PER_SECOND = 5;

function uid(): string {
  const cryptoApi = globalThis.crypto;
  if (cryptoApi && typeof cryptoApi.randomUUID === 'function') {
    return cryptoApi.randomUUID();
  }
  return `${Date.now().toString(36)}-${Math.floor(Math.random() * 1e9).toString(36)}`;
}

/**
 * In-browser authoritative simulation. This is the same pure engine the
 * server uses, so the GitHub Pages build is fully playable offline.
 */
export class SoloAdapter implements GameAdapter {
  readonly mode = 'solo' as const;
  private state: WorldState;
  private speed = 1;
  private paused = false;
  private readonly listeners = new Set<() => void>();
  private readonly ai: AiStatus = { ...defaultAiStatus(), provider: 'disabled' };
  private proposals = new Map<
    string,
    { commands: Command[]; revision: number; expiresAt: number }
  >();
  private accumulator = 0;
  private lastFrame = performance.now();
  private lastPublish = 0;
  private raf = 0;
  private disposed = false;

  constructor() {
    this.state = createWorld({
      seed: 42,
      preset: 'new-beginnings',
      population: 30,
      width: 64,
      height: 64
    });
    this.lastFrame = performance.now();
    this.raf = requestAnimationFrame(this.frame);
  }

  private frame = (now: number): void => {
    if (this.disposed) return;
    const delta = Math.min(250, Math.max(0, now - this.lastFrame));
    this.lastFrame = now;
    if (!this.paused && this.speed > 0) {
      this.accumulator += (delta * BASE_TICKS_PER_SECOND * this.speed) / 1000;
      let steps = Math.min(120, Math.floor(this.accumulator));
      this.accumulator -= steps;
      while (steps > 0) {
        stepWorld(this.state);
        steps -= 1;
      }
    }
    if (now - this.lastPublish >= 200) {
      this.lastPublish = now;
      this.emit();
    }
    this.raf = requestAnimationFrame(this.frame);
  };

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

  setSpeed(speed: number): void {
    if (![0, 1, 2, 5, 20].includes(speed)) return;
    this.speed = speed;
    this.paused = speed === 0;
    this.accumulator = 0;
    this.emit();
  }

  async apply(commands: Command[]): Promise<CommandResult> {
    const result = applyCommands(this.state, commands);
    if (!result.ok) {
      return { ok: false, revision: this.state.revision, issues: result.issues };
    }
    this.state = result.state;
    this.emit();
    return {
      ok: true,
      revision: this.state.revision,
      applied: commands.length,
      events: result.events,
      message: result.message
    };
  }

  async refresh(): Promise<void> {
    this.emit();
  }

  private storage(): Storage | null {
    try {
      return window.localStorage;
    } catch {
      return null;
    }
  }

  async save(name: string, label?: string): Promise<void> {
    const storage = this.storage();
    if (!storage) throw new Error('Browser storage is unavailable.');
    const snapshot = createSnapshot(this.state, label ?? name);
    storage.setItem(`${SAVE_PREFIX}${name}`, serializeSnapshot(snapshot));
  }

  async listSaves(): Promise<SaveMetaView[]> {
    const storage = this.storage();
    if (!storage) return [];
    const results: SaveMetaView[] = [];
    for (let index = 0; index < storage.length; index += 1) {
      const key = storage.key(index);
      if (!key?.startsWith(SAVE_PREFIX)) continue;
      const raw = storage.getItem(key);
      if (!raw) continue;
      const parsed = parseSnapshotJson(raw);
      if (!parsed.ok || !parsed.snapshot) continue;
      results.push({
        name: key.slice(SAVE_PREFIX.length),
        savedAt: parsed.snapshot.savedAt ?? null,
        label: parsed.snapshot.label ?? null,
        day: Math.floor(parsed.snapshot.state.tick / 1440) + 1,
        population: parsed.snapshot.state.characters.length
      });
    }
    return results.sort((a, b) => (b.savedAt ?? '').localeCompare(a.savedAt ?? ''));
  }

  async load(name: string): Promise<void> {
    const storage = this.storage();
    if (!storage) throw new Error('Browser storage is unavailable.');
    const raw = storage.getItem(`${SAVE_PREFIX}${name}`);
    if (!raw) throw new Error('Save not found.');
    const parsed = parseSnapshotJson(raw);
    if (!parsed.ok || !parsed.snapshot) throw new Error(parsed.error ?? 'Save is corrupt.');
    this.state = parsed.snapshot.state;
    this.accumulator = 0;
    this.emit();
  }

  async deleteSave(name: string): Promise<void> {
    this.storage()?.removeItem(`${SAVE_PREFIX}${name}`);
  }

  async newWorld(seed?: number, preset?: string): Promise<void> {
    this.state = createWorld({
      seed: seed ?? Math.floor(Math.random() * 1_000_000),
      preset: preset ?? 'new-beginnings',
      population: 30,
      width: 64,
      height: 64
    });
    this.accumulator = 0;
    this.emit();
  }

  async nl(text: string): Promise<NlResult> {
    const targets = [
      ...this.state.characters.map((character) => ({
        id: character.id,
        name: character.name,
        kind: 'character' as const
      })),
      ...this.state.structures.map((structure) => ({
        id: structure.id,
        name: structure.name,
        kind: 'structure' as const
      }))
    ];
    const translated = translateLocally(text, targets);
    const mapping = mapIntents(this.state, translated.intents);
    let commands = mapping.commands;
    let preview = commands.length > 0 ? previewCommands(this.state, commands) : null;
    if (preview && !preview.ok) {
      commands = commands.filter((command) => previewCommands(this.state, [command]).ok);
      preview = commands.length > 0 ? previewCommands(this.state, commands) : null;
    }
    const validIds = new Set(commands.map((command) => command.commandId));
    const proposals = mapping.proposals.filter((proposal) =>
      validIds.has(proposal.command.commandId)
    );
    const intentIssues: CommandIssue[] = mapping.issues.map((message, index) => ({
      commandId: '',
      index,
      code: 'intent',
      message: message.slice(0, 200)
    }));
    let token: string | null = null;
    if (commands.length > 0 && preview?.ok) {
      token = uid();
      this.proposals.set(token, {
        commands,
        revision: this.state.revision,
        expiresAt: Date.now() + 120_000
      });
    }
    return {
      ok: commands.length > 0 && (preview?.ok ?? false),
      source: 'offline',
      message: [translated.message, ...mapping.issues].filter(Boolean).join(' '),
      proposals,
      issues: [...intentIssues, ...(preview?.issues ?? [])],
      preview,
      token
    };
  }

  async confirmNl(token: string): Promise<CommandResult> {
    const entry = this.proposals.get(token);
    if (!entry || entry.expiresAt <= Date.now()) {
      this.proposals.delete(token);
      return {
        ok: false,
        revision: this.state.revision,
        issues: [
          { commandId: '', index: 0, code: 'proposal_expired', message: 'Preview again.' }
        ]
      };
    }
    if (entry.revision !== this.state.revision) {
      this.proposals.delete(token);
      return {
        ok: false,
        revision: this.state.revision,
        issues: [
          {
            commandId: '',
            index: 0,
            code: 'stale_proposal',
            message: 'The world changed. Review the proposal again.'
          }
        ]
      };
    }
    this.proposals.delete(token);
    return this.apply(entry.commands);
  }

  async dialogue(characterId: string, question: string): Promise<DialogueResult> {
    const character = this.state.characters.find((candidate) => candidate.id === characterId);
    if (!character) return { reply: 'That person is not here.', source: 'offline' };
    if (character.needs.hunger < 30) {
      return {
        reply: `${character.name} looks at you with hollow eyes. "My family needs bread before words."`,
        source: 'offline'
      };
    }
    if (character.needs.health < 45) {
      return { reply: `${character.name} winces. "I am hurt. Will you heal me?"`, source: 'offline' };
    }
    if (question.toLowerCase().includes('pray') || character.needs.purpose < 35) {
      return {
        reply: `${character.name} glances toward the shrine. "I have prayed. Are you listening?"`,
        source: 'offline'
      };
    }
    return {
      reply: `${character.name} bows their head. "The village endures. What would you have of me?"`,
      source: 'offline'
    };
  }

  async oracle(focus: string): Promise<OracleResult> {
    return offlineOracle(this.state, focus);
  }

  async chronicle(): Promise<ChronicleResult> {
    return offlineChronicle(this.state);
  }

  async innerVoice(characterId: string): Promise<import('./types.js').InnerVoiceResult> {
    return offlineInnerVoice(this.state, characterId);
  }

  async setAiPaused(): Promise<void> {
    // AI is unavailable in the pure browser build.
  }

  onUpdate(listener: () => void): () => void {
    this.listeners.add(listener);
    return () => this.listeners.delete(listener);
  }

  dispose(): void {
    this.disposed = true;
    cancelAnimationFrame(this.raf);
    this.listeners.clear();
  }
}
