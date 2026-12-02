import type {
  Character,
  EventVisibility,
  GameEvent,
  Position,
  Relationship,
  RelationshipDimension,
  WorldState
} from '@genesis/contracts';
import { MAX_EVENTS, MAX_MEMORIES_PER_CHARACTER } from '@genesis/contracts';
import { clamp, euclideanSquared } from './stateUtils.js';

export interface EmitEventInput {
  type: string;
  message: string;
  participants?: string[];
  location?: Position | null;
  causes?: number[];
  visibility?: EventVisibility;
  importance?: number;
  payload?: Record<string, string | number | boolean | null>;
}

/**
 * Append an immutable event. Causes must reference earlier event IDs; invalid
 * or future causes are dropped so the causal graph stays acyclic.
 */
export function emitEvent(state: WorldState, input: EmitEventInput): GameEvent {
  const event: GameEvent = {
    id: state.nextEventId,
    tick: state.tick,
    type: input.type.slice(0, 48),
    participants: (input.participants ?? []).slice(0, 24),
    location: input.location ?? null,
    causes: (input.causes ?? [])
      .filter((cause) => Number.isInteger(cause) && cause > 0 && cause < state.nextEventId)
      .slice(0, 12),
    visibility: input.visibility ?? 'public',
    importance: clamp(input.importance ?? 2, 1, 5),
    message: input.message.slice(0, 240),
    payload: input.payload ?? {}
  };
  state.nextEventId += 1;
  state.events.push(event);
  pruneEvents(state);
  return event;
}

export function pruneEvents(state: WorldState): void {
  if (state.events.length <= MAX_EVENTS) return;
  state.events.sort((a, b) => a.id - b.id);
  const removed = state.events.splice(0, state.events.length - MAX_EVENTS);
  const removedIds = new Set(removed.map((event) => event.id));
  if (removedIds.size === 0) return;
  for (const event of state.events) {
    if (event.causes.some((cause) => removedIds.has(cause))) {
      event.causes = event.causes.filter((cause) => !removedIds.has(cause));
    }
  }
}

export interface MemoryInput {
  event: GameEvent | null;
  type?: string;
  subjectId?: string | null;
  impact: number;
  importance: number;
  source: 'direct' | 'witness' | 'testimony';
}

export function addMemory(state: WorldState, character: Character, input: MemoryInput): void {
  const existing =
    input.event === null
      ? undefined
      : character.memories.find((memory) => memory.eventId === input.event?.id);
  if (existing) {
    existing.impact = clamp(input.impact, -100, 100);
    existing.importance = clamp(Math.round(input.importance), 1, 5) as number;
    return;
  }
  character.memories.push({
    id: state.nextMemorySeq,
    eventId: input.event?.id ?? null,
    tick: state.tick,
    type: (input.type ?? input.event?.type ?? 'event').slice(0, 64),
    subjectId: input.subjectId ?? input.event?.participants?.[0] ?? null,
    impact: clamp(input.impact, -100, 100),
    importance: clamp(Math.round(input.importance), 1, 5),
    source: input.source
  });
  state.nextMemorySeq += 1;
  if (character.memories.length > MAX_MEMORIES_PER_CHARACTER) {
    character.memories.sort((a, b) => a.importance - b.importance || a.tick - b.tick || a.id - b.id);
    character.memories.shift();
  }
}

export function rememberEvent(
  state: WorldState,
  event: GameEvent,
  character: Character,
  impact: number,
  source: 'direct' | 'witness' | 'testimony' = 'witness'
): void {
  addMemory(state, character, {
    event,
    subjectId: event.participants[0] ?? null,
    impact,
    importance: event.importance,
    source
  });
}

/** Alive characters near a location who can see a public event. */
export function witnessesOf(
  state: WorldState,
  location: Position | null,
  radiusTiles: number
): Character[] {
  if (!location) return [];
  const radiusSquared = radiusTiles * radiusTiles;
  return state.characters
    .filter((character) => euclideanSquared(character.pos, location) <= radiusSquared)
    .sort((a, b) => (a.id < b.id ? -1 : a.id > b.id ? 1 : 0));
}

const DEFAULT_RELATIONSHIP: Relationship = {
  affection: 0,
  trust: 0,
  respect: 0,
  fear: 0,
  resentment: 0
};

export function relationshipTo(character: Character, otherId: string): Relationship {
  const existing = character.relationships[otherId];
  if (existing) return existing;
  const created: Relationship = { ...DEFAULT_RELATIONSHIP };
  character.relationships[otherId] = created;
  return created;
}

export function adjustRelationship(
  from: Character,
  to: Character,
  deltas: Partial<Record<RelationshipDimension, number>>
): void {
  const relationship = relationshipTo(from, to.id);
  for (const dimension of Object.keys(deltas) as RelationshipDimension[]) {
    const delta = deltas[dimension];
    if (typeof delta !== 'number') continue;
    relationship[dimension] = clamp(relationship[dimension] + delta, 0, 100);
  }
}

export function adjustDivine(
  character: Character,
  deltas: Partial<Record<keyof Character['divine'], number>>
): void {
  for (const key of Object.keys(deltas) as Array<keyof Character['divine']>) {
    const delta = deltas[key];
    if (typeof delta !== 'number') continue;
    character.divine[key] = clamp(character.divine[key] + delta, 0, 100);
  }
}
