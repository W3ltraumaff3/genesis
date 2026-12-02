import type { Snapshot, WorldState } from '@genesis/contracts';
import { SCHEMA_VERSION, hashWorldState, snapshotSchema } from '@genesis/contracts';

export interface SnapshotParseResult {
  ok: boolean;
  snapshot?: Snapshot;
  error?: string;
}

export function createSnapshot(state: WorldState, label?: string): Snapshot {
  return {
    schemaVersion: SCHEMA_VERSION,
    savedAt: new Date().toISOString(),
    ...(label ? { label: label.slice(0, 80) } : {}),
    state: structuredClone(state)
  };
}

export function serializeSnapshot(snapshot: Snapshot): string {
  return JSON.stringify(snapshot);
}

export function parseSnapshotJson(json: string, maxBytes = 16 * 1024 * 1024): SnapshotParseResult {
  if (new TextEncoder().encode(json).length > maxBytes) {
    return { ok: false, error: 'Save file is too large.' };
  }
  let parsed: unknown;
  try {
    parsed = JSON.parse(json);
  } catch {
    return { ok: false, error: 'Save file is not valid JSON.' };
  }
  const result = snapshotSchema.safeParse(parsed);
  if (!result.success) {
    return {
      ok: false,
      error: result.error.issues
        .slice(0, 3)
        .map((issue) => `${issue.path.join('.') || 'root'}: ${issue.message}`)
        .join('; ')
    };
  }
  return { ok: true, snapshot: result.data };
}

export function restoreSnapshot(input: unknown): WorldState {
  const result = snapshotSchema.safeParse(input);
  if (!result.success) {
    throw new Error(`Incompatible or corrupt save: ${result.error.issues[0]?.message ?? 'unknown error'}`);
  }
  return result.data.state;
}

export function snapshotHash(state: WorldState): string {
  return hashWorldState(state);
}

export function describeSnapshot(snapshot: Snapshot): string {
  return `${snapshot.state.settlementName} — day ${Math.floor(snapshot.state.tick / 1440) + 1}, ${snapshot.state.characters.length} people`;
}
