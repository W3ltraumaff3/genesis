import { describe, expect, it } from 'vitest';
import { hashWorldState } from '@genesis/contracts';
import type { Command, WorldState } from '@genesis/contracts';
import {
  ReplayRecorder,
  advanceWorld,
  applyCommands,
  checkInvariants,
  computeMetrics,
  createPrayer,
  createSnapshot,
  createWorld,
  findPath,
  parseSnapshotJson,
  prayerTick,
  previewCommands,
  replayWorld,
  restoreSnapshot,
  serializeSnapshot
} from '../src/index.js';
import { Rng } from '../src/rng.js';

function base(commandId: string): { commandId: string; source: 'player' } {
  return { commandId, source: 'player' };
}

function apply(state: WorldState, command: Command): WorldState {
  const result = applyCommands(state, [command]);
  if (!result.ok) throw new Error(result.message);
  return result.state;
}

function findWater(state: WorldState): { x: number; y: number } {
  for (let y = 0; y < state.height; y += 1) {
    for (let x = 0; x < state.width; x += 1) {
      if (state.terrain[y * state.width + x]?.kind === 'water') return { x, y };
    }
  }
  throw new Error('no water found');
}

function findWalkable(state: WorldState): { x: number; y: number } {
  for (let y = 0; y < state.height; y += 1) {
    for (let x = 0; x < state.width; x += 1) {
      const tile = state.terrain[y * state.width + x];
      if (tile?.passable && !tile.structureId) return { x, y };
    }
  }
  throw new Error('no walkable tile found');
}

describe('determinism and persistence', () => {
  it('produces identical state hashes for identical seeds', () => {
    const a = createWorld({ seed: 1234 });
    const b = createWorld({ seed: 1234 });
    expect(a.characters.length).toBe(30);
    expect(a.structures.length).toBeGreaterThan(10);
    advanceWorld(a, 1440 * 2);
    advanceWorld(b, 1440 * 2);
    expect(hashWorldState(a)).toBe(hashWorldState(b));
  });

  it('round-trips a snapshot without divergence', () => {
    const state = createWorld({ seed: 77 });
    advanceWorld(state, 600);
    const snapshot = createSnapshot(state, 'test');
    const parsed = parseSnapshotJson(serializeSnapshot(snapshot));
    expect(parsed.ok).toBe(true);
    const restored = restoreSnapshot(parsed.snapshot);
    expect(hashWorldState(restored)).toBe(hashWorldState(state));
    advanceWorld(state, 300);
    advanceWorld(restored, 300);
    expect(hashWorldState(restored)).toBe(hashWorldState(state));
  });

  it('replays recorded commands to the same final hash', () => {
    let state = createWorld({ seed: 9 });
    const recorder = new ReplayRecorder(hashWorldState(state));
    advanceWorld(state, 120);
    const rain: Command = {
      ...base('cmd-rain'),
      type: 'setWeather',
      weatherKind: 'rain',
      durationMinutes: 360
    };
    recorder.record(state, rain);
    state = apply(state, rain);
    advanceWorld(state, 240);
    const target = state.characters[0];
    const bless: Command = {
      ...base('cmd-bless'),
      type: 'bless',
      targetId: target.id,
      blessing: 'mood'
    };
    recorder.record(state, bless);
    state = apply(state, bless);
    advanceWorld(state, 120);
    const file = recorder.toFile(state, {
      preset: 'new-beginnings',
      population: 30,
      width: 64,
      height: 64
    });
    const replay = replayWorld(file);
    expect(replay.ok).toBe(true);
    expect(replay.applied).toBe(2);
    expect(replay.hash).toBe(hashWorldState(state));
  });

  it('applies a command batch atomically', () => {
    const state = createWorld({ seed: 5 });
    const before = hashWorldState(state);
    const water = findWater(state);
    const result = applyCommands(state, [
      {
        ...base('cmd-rain'),
        type: 'setWeather',
        weatherKind: 'rain',
        durationMinutes: 300
      },
      {
        ...base('cmd-spawn'),
        type: 'spawnCitizen',
        at: water,
        name: 'Test Person'
      }
    ]);
    expect(result.ok).toBe(false);
    expect(result.issues.length).toBe(1);
    expect(hashWorldState(state)).toBe(before);
    expect(result.state).toBe(state);
  });
});

describe('god commands', () => {
  it('rejects an invalid drop and accepts a safe one', () => {
    const state = createWorld({ seed: 21 });
    const character = state.characters[0];
    const water = findWater(state);
    const invalid = applyCommands(state, [
      {
        ...base('cmd-move'),
        type: 'moveEntity',
        entityKind: 'character',
        entityId: character.id,
        to: water
      }
    ]);
    expect(invalid.ok).toBe(false);
    expect(invalid.issues[0]?.code).toBe('invalid-drop');

    const safe = findWalkable(state);
    const moved = apply(state, {
      ...base('cmd-move-2'),
      type: 'moveEntity',
      entityKind: 'character',
      entityId: character.id,
      to: safe
    });
    expect(moved.characters.find((candidate) => candidate.id === character.id)?.pos).toEqual(safe);
    expect(moved.events.some((event) => event.type === 'divine:hand-move')).toBe(true);
  });

  it('creates resources with an explicit ledger source', () => {
    const state = createWorld({ seed: 22 });
    const before = state.market.inventory.food;
    const next = apply(state, {
      ...base('cmd-food'),
      type: 'spawnResource',
      good: 'food',
      amount: 25,
      at: { x: 32, y: 32 }
    });
    expect(next.market.inventory.food).toBe(before + 25);
    expect(next.ledger.sources['divine:food']).toBe(25);
    expect(checkInvariants(next, { conservation: true })).toEqual([]);
  });

  it('records hidden trait edits without public divine reputation changes', () => {
    const state = createWorld({ seed: 23 });
    const character = state.characters[0];
    const belief = character.divine.belief;
    const next = apply(state, {
      ...base('cmd-trait'),
      type: 'setTrait',
      targetId: character.id,
      trait: 'greed',
      value: 90
    });
    const updated = next.characters.find((candidate) => candidate.id === character.id);
    expect(updated?.traits.greed).toBe(90);
    expect(updated?.divine.belief).toBe(belief);
    const event = next.events.find((candidate) => candidate.type === 'divine:edited-trait');
    expect(event?.visibility).toBe('hidden');
    expect(event?.payload.prior).toBe(character.traits.greed);
  });

  it('differentiates blessing gratitude from curse fear', () => {
    const state = createWorld({ seed: 24 });
    const character = state.characters.find((candidate) => candidate.profession === 'farmer')!;
    character.needs.health = 40;
    const blessed = apply(state, {
      ...base('cmd-bless'),
      type: 'bless',
      targetId: character.id,
      blessing: 'heal'
    });
    const afterBless = blessed.characters.find((candidate) => candidate.id === character.id)!;
    expect(afterBless.needs.health).toBeGreaterThan(60);
    expect(afterBless.divine.gratitude).toBeGreaterThan(character.divine.gratitude);
    const cursed = apply(blessed, {
      ...base('cmd-curse'),
      type: 'curse',
      targetId: character.id,
      curse: 'mood',
      durationMinutes: 120
    });
    const afterCurse = cursed.characters.find((candidate) => candidate.id === character.id)!;
    expect(afterCurse.divine.fear).toBeGreaterThan(afterBless.divine.fear);
    expect(cursed.effects.length).toBeGreaterThan(0);
  });

  it('grants a prayer and records the cause', () => {
    const state = createWorld({ seed: 25 });
    const character = state.characters[0];
    character.needs.health = 30;
    state.prayers.push({
      id: 'prayer_1',
      characterId: character.id,
      kind: 'healing',
      status: 'open',
      createdTick: state.tick,
      expiresTick: state.tick + 100,
      resolvedTick: null,
      reason: 'test prayer'
    });
    state.nextPrayerSeq = 2;
    const next = apply(state, {
      ...base('cmd-prayer'),
      type: 'respondPrayer',
      prayerId: 'prayer_1',
      response: 'grant'
    });
    expect(next.prayers.find((prayer) => prayer.id === 'prayer_1')?.status).toBe('granted');
    const updated = next.characters.find((candidate) => candidate.id === character.id)!;
    expect(updated.needs.health).toBeGreaterThan(50);
    expect(updated.divine.gratitude).toBeGreaterThan(character.divine.gratitude);
  });

  it('shows a pending suggestion before the character decides', () => {
    const state = createWorld({ seed: 26 });
    const character = state.characters[0];
    const suggested = apply(state, {
      ...base('cmd-suggest'),
      type: 'suggestGoal',
      targetId: character.id,
      goal: 'pray'
    });
    const pending = suggested.characters.find((candidate) => candidate.id === character.id);
    expect(pending?.pendingSuggestion?.goal).toBe('pray');
    advanceWorld(suggested, 40);
    const decided = suggested.characters.find((candidate) => candidate.id === character.id);
    expect(decided?.pendingSuggestion).toBeNull();
    expect(
      suggested.events.some(
        (event) =>
          event.type === 'divine:suggestion-accepted' || event.type === 'divine:suggestion-refused'
      )
    ).toBe(true);
  });

  it('previews affected entities without mutating world state', () => {
    const state = createWorld({ seed: 27 });
    const farm = state.structures.find((structure) => structure.type === 'farm');
    expect(farm).toBeDefined();
    const before = hashWorldState(state);
    const preview = previewCommands(state, [
      {
        ...base('cmd-fire'),
        type: 'startFire',
        at: { x: (farm?.x ?? 32) + 1, y: (farm?.y ?? 32) + 1 },
        radius: 1
      }
    ]);
    expect(preview.issues).toEqual([]);
    expect(preview.affectedTiles + preview.affectedStructures).toBeGreaterThan(0);
    expect(hashWorldState(state)).toBe(before);
  });
});

describe('prayers and pathfinding', () => {
  it('deduplicates open prayers for the same person', () => {
    const state = createWorld({ seed: 30 });
    const character = state.characters[0];
    const rng = new Rng(state.rngState);
    state.prayers.push({
      id: 'prayer_existing',
      characterId: character.id,
      kind: 'food',
      status: 'open',
      createdTick: state.tick,
      expiresTick: state.tick + 100,
      resolvedTick: null,
      reason: 'already praying'
    });
    expect(createPrayer(state, character, 'food', rng)).toBeNull();
  });

  it('expires prayers on schedule', () => {
    const state = createWorld({ seed: 31 });
    const character = state.characters[0];
    state.prayers.push({
      id: 'prayer_expiring',
      characterId: character.id,
      kind: 'safety',
      status: 'open',
      createdTick: state.tick,
      expiresTick: state.tick + 1,
      resolvedTick: null,
      reason: 'soon gone'
    });
    state.tick += 5;
    prayerTick(state, new Rng(state.rngState));
    expect(state.prayers.find((prayer) => prayer.id === 'prayer_expiring')?.status).toBe('expired');
  });

  it('finds paths only over passable terrain', () => {
    const state = createWorld({ seed: 32 });
    const start = findWalkable(state);
    const water = findWater(state);
    expect(findPath(state, start, water)).toBeNull();
    const goal = { x: start.x + 1, y: start.y };
    const goalTile =
      start.x + 1 < state.width ? state.terrain[goal.y * state.width + goal.x] : undefined;
    if (goalTile?.passable) {
      const path = findPath(state, start, goal);
      expect(path).not.toBeNull();
      expect(path?.length).toBe(1);
    }
  });
});

describe('long-run stability', () => {
  it('survives ten days with valid ledgers and no negative state', () => {
    const state = createWorld({ seed: 42 });
    advanceWorld(state, 1440 * 10);
    const errors = checkInvariants(state, { conservation: true });
    expect(errors).toEqual([]);
    const metrics = computeMetrics(state);
    expect(metrics.population).toBe(30);
    expect(metrics.averageNeeds.health).toBeGreaterThan(20);
    expect(metrics.totalMoney).toBeGreaterThan(0);
    expect(metrics.events).toBeGreaterThan(0);
    for (const character of state.characters) {
      for (const value of Object.values(character.needs)) {
        expect(value).toBeGreaterThanOrEqual(0);
        expect(value).toBeLessThanOrEqual(100);
      }
      for (const value of Object.values(character.inventory)) {
        expect(value).toBeGreaterThanOrEqual(0);
      }
      expect(character.money).toBeGreaterThanOrEqual(0);
    }
  }, 120_000);
});
