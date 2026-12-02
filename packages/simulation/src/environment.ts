import type { Fire, Structure, WorldState } from '@genesis/contracts';
import { TICKS_PER_DAY, TICKS_PER_HOUR } from '@genesis/contracts';
import { emitEvent, witnessesOf } from './events.js';
import type { Rng } from './rng.js';
import { adjustDivine } from './events.js';
import { clamp, tileAt } from './stateUtils.js';

const FIRE_DURATION_TICKS = TICKS_PER_HOUR * 2;
const MAX_FIRES = 160;

export function isFireAt(state: WorldState, x: number, y: number): boolean {
  return state.fires.some((fire) => fire.x === x && fire.y === y);
}

export function igniteTile(state: WorldState, x: number, y: number): Fire | null {
  if (state.fires.length >= MAX_FIRES) return null;
  const tile = tileAt(state, x, y);
  if (!tile || tile.kind === 'water' || tile.kind === 'road') return null;
  if (isFireAt(state, x, y)) return null;
  const fire: Fire = {
    id: `fire_${state.nextFireSeq}`,
    x,
    y,
    untilTick: state.tick + FIRE_DURATION_TICKS
  };
  state.nextFireSeq += 1;
  state.fires.push(fire);
  return fire;
}

function destroyStructure(state: WorldState, structure: Structure): void {
  for (let dy = 0; dy < structure.h; dy += 1) {
    for (let dx = 0; dx < structure.w; dx += 1) {
      const tile = tileAt(state, structure.x + dx, structure.y + dy);
      if (!tile) continue;
      tile.structureId = null;
      tile.passable = true;
      tile.kind = 'grass';
      tile.fertility = clamp(tile.fertility, 10, 40);
    }
  }
  state.structures = state.structures.filter((candidate) => candidate.id !== structure.id);
  for (const character of state.characters) {
    if (character.homeId === structure.id) character.homeId = null;
    if (character.workplaceId === structure.id) character.workplaceId = null;
  }
  state.terrainVersion += 1;
  const event = emitEvent(state, {
    type: 'fire:structure-destroyed',
    message: `Fire destroys the ${structure.name.toLowerCase()}.`,
    location: { x: structure.x, y: structure.y },
    importance: 4,
    visibility: 'public',
    payload: { structureId: structure.id, structureType: structure.type }
  });
  for (const witness of witnessesOf(state, event.location, 18)) {
    adjustDivine(witness, { fear: 2 });
    witness.needs.safety = clamp(witness.needs.safety - 10, 0, 100);
  }
}

export function environmentTick(state: WorldState, rng: Rng): void {
  if (state.weather.kind !== 'clear' && state.tick >= state.weather.untilTick) {
    const previous = state.weather.kind;
    state.weather = {
      kind: 'clear',
      untilTick: state.tick + TICKS_PER_DAY,
      intensity: 0.4
    };
    emitEvent(state, {
      type: 'weather:cleared',
      message: 'The skies clear over the valley.',
      importance: 2,
      visibility: 'public',
      payload: { previous }
    });
  }

  if (state.weather.kind === 'rain' && state.fires.length > 0) {
    state.fires = [];
    emitEvent(state, {
      type: 'fire:extinguished',
      message: 'Rain smothers the fires.',
      importance: 3,
      visibility: 'public',
      payload: { cause: 'rain' }
    });
  }

  const remaining: Fire[] = [];
  for (const fire of state.fires) {
    if (fire.untilTick <= state.tick) continue;
    const tile = tileAt(state, fire.x, fire.y);
    if (!tile || tile.kind === 'water') continue;
    if (tile.structureId) {
      const structure = state.structures.find((candidate) => candidate.id === tile.structureId);
      if (structure) {
        structure.condition = clamp(structure.condition - 0.4, 0, 100);
        if (structure.condition <= 0) destroyStructure(state, structure);
      }
    }
    if (rng.chance(0.008)) {
      const offsets = [
        { x: 1, y: 0 },
        { x: -1, y: 0 },
        { x: 0, y: 1 },
        { x: 0, y: -1 }
      ];
      const offset = offsets[rng.int(0, offsets.length - 1)];
      const nx = fire.x + offset.x;
      const ny = fire.y + offset.y;
      const neighbour = tileAt(state, nx, ny);
      if (neighbour && (neighbour.kind === 'forest' || neighbour.structureId)) {
        igniteTile(state, nx, ny);
      }
    }
    remaining.push(fire);
  }
  state.fires = remaining;

  if (state.effects.length > 0) {
    state.effects = state.effects.filter((effect) => effect.untilTick > state.tick);
  }

  if (state.tick % TICKS_PER_DAY === TICKS_PER_HOUR) {
    const delta =
      state.weather.kind === 'drought' ? -1.6 : state.weather.kind === 'rain' ? 0.9 : 0.1;
    for (const tile of state.terrain) {
      if (tile.kind === 'farm' || tile.kind === 'grass') {
        const drift = state.weather.kind === 'clear' && tile.fertility < 55 ? 0.3 : 0;
        tile.fertility = clamp(tile.fertility + delta + drift, 5, 100);
      }
    }
    emitEvent(state, {
      type: 'environment:season-day',
      message:
        state.weather.kind === 'drought'
          ? 'Another dry day bakes the fields.'
          : state.weather.kind === 'rain'
            ? 'Rain soaks into the fields.'
            : 'A calm day settles over the fields.',
      importance: 1,
      visibility: 'public',
      payload: { weather: state.weather.kind }
    });
  }
}
