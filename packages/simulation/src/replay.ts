import type { Command, ReplayEntry, ReplayFile, WorldState } from '@genesis/contracts';
import { PROTOCOL_VERSION, hashWorldState, replayFileSchema } from '@genesis/contracts';
import type { PresetId } from '@genesis/contracts';
import { applyCommands } from './commands.js';
import { stepWorld } from './engine.js';
import { createWorld } from './worldgen.js';

export class ReplayRecorder {
  readonly entries: ReplayEntry[] = [];
  private sequence = 0;

  constructor(private readonly startingStateHash: string) {}

  record(state: WorldState, command: Command): void {
    this.entries.push({ tick: state.tick, sequence: this.sequence, command });
    this.sequence += 1;
  }

  clear(): void {
    this.entries.length = 0;
    this.sequence = 0;
  }

  get size(): number {
    return this.entries.length;
  }

  toFile(
    state: WorldState,
    options: {
      preset: string;
      population: number;
      width: number;
      height: number;
    }
  ): ReplayFile {
    return {
      format: 'genesis-replay',
      protocolVersion: PROTOCOL_VERSION,
      seed: state.seed,
      preset: options.preset,
      population: options.population,
      width: options.width,
      height: options.height,
      startingStateHash: this.startingStateHash,
      entries: structuredClone(this.entries),
      finalTick: state.tick,
      finalHash: hashWorldState(state)
    };
  }
}

export interface ReplayRunResult {
  ok: boolean;
  state: WorldState | null;
  hash: string | null;
  error: string | null;
  applied: number;
}

/**
 * Re-run a recorded command log from a fresh seeded world. The state hash must
 * match exactly when the world is deterministic.
 */
export function replayWorld(input: ReplayFile): ReplayRunResult {
  const parsed = replayFileSchema.safeParse(input);
  if (!parsed.success) {
    return {
      ok: false,
      state: null,
      hash: null,
      error: `Invalid replay file: ${parsed.error.issues[0]?.message ?? 'unknown'}`,
      applied: 0
    };
  }
  const file = parsed.data;
  const state = createWorld({
    seed: file.seed,
    preset: file.preset as PresetId,
    population: file.population,
    width: file.width,
    height: file.height
  });
  const startingHash = hashWorldState(state);
  if (startingHash !== file.startingStateHash) {
    return {
      ok: false,
      state: null,
      hash: null,
      error: `Starting state hash mismatch: expected ${file.startingStateHash}, got ${startingHash}`,
      applied: 0
    };
  }

  const byTick = new Map<number, ReplayEntry[]>();
  for (const entry of file.entries) {
    if (entry.tick > file.finalTick) continue;
    const list = byTick.get(entry.tick) ?? [];
    list.push(entry);
    byTick.set(entry.tick, list);
  }
  for (const list of byTick.values()) list.sort((a, b) => a.sequence - b.sequence);

  let applied = 0;
  const applyAt = (tick: number): string | null => {
    const entries = byTick.get(tick);
    if (!entries || entries.length === 0) return null;
    for (const entry of entries) {
      const result = applyCommands(state, [entry.command]);
      if (!result.ok) {
        return `Command ${entry.command.commandId} at tick ${tick} failed: ${result.message}`;
      }
      Object.assign(state, result.state);
      applied += 1;
    }
    return null;
  };

  const startTick = state.tick;
  if (file.finalTick < startTick) {
    return {
      ok: false,
      state: null,
      hash: null,
      error: `Replay ends at tick ${file.finalTick}, before the world starts at ${startTick}.`,
      applied
    };
  }
  const initialError = applyAt(startTick);
  if (initialError) {
    return { ok: false, state: null, hash: null, error: initialError, applied };
  }
  for (let tick = startTick + 1; tick <= file.finalTick; tick += 1) {
    stepWorld(state);
    const error = applyAt(state.tick);
    if (error) return { ok: false, state: null, hash: null, error, applied };
  }

  const hash = hashWorldState(state);
  if (file.finalHash && hash !== file.finalHash) {
    return {
      ok: false,
      state,
      hash,
      error: `Final state hash mismatch: expected ${file.finalHash}, got ${hash}`,
      applied
    };
  }
  return { ok: true, state, hash, error: null, applied };
}
