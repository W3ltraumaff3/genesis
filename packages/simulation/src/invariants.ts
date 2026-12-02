import type { WorldState } from '@genesis/contracts';
import {
  GOODS,
  MAX_EVENTS,
  MAX_MEMORIES_PER_CHARACTER
} from '@genesis/contracts';
import {
  isPassable,
  sortedCharacters,
  tileAt,
  totalGoodsInWorld,
  totalMoneyInWorld
} from './stateUtils.js';

export interface InvariantOptions {
  /** Verify the source/sink ledger accounts for every unit in the world. */
  conservation?: boolean;
}

export function checkInvariants(
  state: WorldState,
  options: InvariantOptions = { conservation: true }
): string[] {
  const errors: string[] = [];
  const fail = (message: string): void => {
    if (errors.length < 40) errors.push(message);
  };

  if (state.terrain.length !== state.width * state.height) {
    fail(`terrain length ${state.terrain.length} != ${state.width * state.height}`);
  }
  if (!Number.isInteger(state.tick) || state.tick < 0) fail('tick is not a non-negative integer');
  if (state.characters.length > 200) fail('too many characters');
  if (state.events.length > MAX_EVENTS) fail('event log is not bounded');

  const characterIds = new Set<string>();
  for (const character of sortedCharacters(state)) {
    if (characterIds.has(character.id)) fail(`duplicate character id ${character.id}`);
    characterIds.add(character.id);
    if (
      character.pos.x < 0 ||
      character.pos.y < 0 ||
      character.pos.x >= state.width ||
      character.pos.y >= state.height
    ) {
      fail(`${character.id} is outside the world`);
    } else if (!isPassable(state, character.pos.x, character.pos.y)) {
      fail(`${character.id} stands on an impassable tile (${character.pos.x},${character.pos.y})`);
    }
    for (const key of Object.keys(character.needs) as Array<keyof typeof character.needs>) {
      const value = character.needs[key];
      if (!Number.isFinite(value) || value < 0 || value > 100) {
        fail(`${character.id} need ${key} out of range: ${value}`);
      }
    }
    for (const key of Object.keys(character.traits) as Array<keyof typeof character.traits>) {
      const value = character.traits[key];
      if (!Number.isFinite(value) || value < 0 || value > 100) {
        fail(`${character.id} trait ${key} out of range: ${value}`);
      }
    }
    for (const key of GOODS) {
      const value = character.inventory[key];
      if (!Number.isInteger(value) || value < 0) {
        fail(`${character.id} inventory ${key} invalid: ${value}`);
      }
    }
    if (!Number.isInteger(character.money) || character.money < 0) {
      fail(`${character.id} money invalid: ${character.money}`);
    }
    if (character.memories.length > MAX_MEMORIES_PER_CHARACTER) {
      fail(`${character.id} has ${character.memories.length} memories`);
    }
    if (character.action) {
      if (character.action.pathIndex > character.action.path.length) {
        fail(`${character.id} action path index out of range`);
      }
      for (const step of character.action.path) {
        if (step.x < 0 || step.y < 0 || step.x >= state.width || step.y >= state.height) {
          fail(`${character.id} action path leaves the world`);
          break;
        }
      }
    }
  }

  for (const key of GOODS) {
    if (state.market.inventory[key] < 0) fail(`market inventory ${key} negative`);
    if (state.market.prices[key] < 1) fail(`market price ${key} below one`);
  }
  if (state.market.cash < 0) fail('market cash negative');
  if (state.treasury.money < 0) fail('treasury money negative');
  if (state.treasury.foodReserve < 0) fail('treasury food reserve negative');

  for (const structure of state.structures) {
    if (
      structure.x < 0 ||
      structure.y < 0 ||
      structure.x + structure.w > state.width ||
      structure.y + structure.h > state.height
    ) {
      fail(`${structure.id} footprint outside world`);
    }
    if (!Number.isFinite(structure.condition) || structure.condition < 0 || structure.condition > 100) {
      fail(`${structure.id} condition out of range`);
    }
  }

  for (const fire of state.fires) {
    if (fire.x < 0 || fire.y < 0 || fire.x >= state.width || fire.y >= state.height) {
      fail(`${fire.id} outside world`);
    }
  }

  const eventIds = new Set<number>();
  for (const event of state.events) {
    if (eventIds.has(event.id)) fail(`duplicate event id ${event.id}`);
    eventIds.add(event.id);
    for (const cause of event.causes) {
      if (cause >= event.id) fail(`event ${event.id} has a non-acyclic cause ${cause}`);
    }
  }

  if (options.conservation) {
    for (const good of GOODS) {
      const sources = state.ledger.sources[good] ?? 0;
      const directSources = state.ledger.sources[`world:${good}`] ?? 0;
      const productionSources = state.ledger.sources[`production:${good}`] ?? 0;
      const divineSources = state.ledger.sources[`divine:${good}`] ?? 0;
      const forageSources = state.ledger.sources[`forage:${good}`] ?? 0;
      const knownSources = directSources + productionSources + divineSources + forageSources;
      const sinks =
        (state.ledger.sinks[`consumption:${good}`] ?? 0) +
        (state.ledger.sinks[`production-input:${good}`] ?? 0) +
        (state.ledger.sinks[`repair:${good}`] ?? 0) +
        (state.ledger.sinks[`trade:export:${good}`] ?? 0);
      const inWorld = totalGoodsInWorld(state, good);
      if (knownSources - sinks !== inWorld) {
        fail(
          `${good} conservation broken: sources ${knownSources} - sinks ${sinks} != in world ${inWorld} (total ledger sources ${sources})`
        );
      }
    }
    const moneySources =
      (state.ledger.sources['world:money'] ?? 0) +
      (state.ledger.sources['divine:money'] ?? 0) +
      (state.ledger.sources['trade:export-money'] ?? 0);
    const moneyInWorld = totalMoneyInWorld(state);
    if (moneySources !== moneyInWorld) {
      fail(`money conservation broken: sources ${moneySources} != in world ${moneyInWorld}`);
    }
  }

  for (const character of state.characters) {
    for (const [otherId] of Object.entries(character.relationships)) {
      if (otherId.startsWith('divine:')) continue;
      if (!characterIds.has(otherId)) {
        fail(`${character.id} has a relationship with missing ${otherId}`);
      }
    }
  }

  // Every structure tile must point back at its structure.
  for (const structure of state.structures) {
    for (let dy = 0; dy < structure.h; dy += 1) {
      for (let dx = 0; dx < structure.w; dx += 1) {
        const tile = tileAt(state, structure.x + dx, structure.y + dy);
        if (!tile || tile.structureId !== structure.id) {
          fail(`${structure.id} footprint is not linked to terrain`);
          dy = structure.h;
          break;
        }
      }
    }
  }

  return errors;
}

export function assertInvariants(state: WorldState, options?: InvariantOptions): void {
  const errors = checkInvariants(state, options);
  if (errors.length > 0) {
    throw new Error(`World invariant violation:\n- ${errors.join('\n- ')}`);
  }
}
