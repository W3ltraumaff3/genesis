import type { Structure, WorldState } from '@genesis/contracts';
import { clamp, hourOfTick, sortedCharacters, sortedStructures } from './stateUtils.js';

/** Needs decay is processed once per ten simulated minutes. */
export function needsTick(state: WorldState): void {
  for (const character of sortedCharacters(state)) {
    const sleeping = character.action?.type === 'sleep' && character.action.phase === 'acting';
    const working = character.action?.type === 'work' && character.action.phase === 'acting';
    const hungerDrain = sleeping ? 0.45 : working ? 0.95 : 0.75;
    character.needs.hunger = clamp(character.needs.hunger - hungerDrain, 0, 100);

    if (sleeping) {
      character.needs.energy = clamp(character.needs.energy + 2.6, 0, 100);
    } else {
      character.needs.energy = clamp(character.needs.energy - (working ? 1.25 : 0.85), 0, 100);
    }

    character.needs.social = clamp(character.needs.social - 0.35, 0, 100);
    character.needs.purpose = clamp(character.needs.purpose - 0.28, 0, 100);

    const fireNearby = state.fires.some(
      (fire) => Math.hypot(fire.x - character.pos.x, fire.y - character.pos.y) <= 5
    );
    if (fireNearby) {
      character.needs.safety = clamp(character.needs.safety - 3, 0, 100);
    } else {
      character.needs.safety = clamp(character.needs.safety + 0.45, 0, 100);
    }

    if (character.needs.hunger <= 2) {
      character.needs.health = clamp(character.needs.health - 1.2, 1, 100);
    } else if (character.needs.energy <= 2) {
      character.needs.health = clamp(character.needs.health - 0.5, 1, 100);
    } else if (character.needs.health < 100) {
      character.needs.health = clamp(character.needs.health + 0.12, 1, 100);
    }

    let happinessTarget =
      (character.needs.hunger +
        character.needs.energy +
        character.needs.health +
        character.needs.safety +
        character.needs.social +
        character.needs.purpose) /
      6;
    for (const effect of state.effects) {
      if (effect.untilTick <= state.tick) continue;
      if (effect.targetId !== character.id) continue;
      if (effect.modifier === 'mood') {
        happinessTarget += effect.kind === 'curse' ? -effect.magnitude / 4 : effect.magnitude / 4;
      }
      if (effect.modifier === 'health') {
        character.needs.health = clamp(character.needs.health + 0.6, 1, 100);
      }
    }
    character.needs.happiness = clamp(
      character.needs.happiness + (happinessTarget - character.needs.happiness) * 0.12,
      0,
      100
    );

    if (state.weather.kind === 'drought') {
      character.needs.happiness = clamp(character.needs.happiness - 0.1, 0, 100);
    }
    if (state.weather.kind === 'rain') {
      character.needs.happiness = clamp(character.needs.happiness - 0.05, 0, 100);
    }
  }
}

function isLit(state: WorldState, structure: Structure): boolean {
  const hour = hourOfTick(state.tick);
  const night = hour >= 19 || hour < 6;
  if (!night) return false;
  return (
    structure.type === 'house' ||
    structure.type === 'tavern' ||
    structure.type === 'market' ||
    structure.type === 'shrine'
  );
}

/** Slow wear, processed every ten ticks alongside needs. */
export function structureWearTick(state: WorldState): void {
  for (const structure of sortedStructures(state)) {
    const weathering =
      state.weather.kind === 'rain' ? 0.02 : state.weather.kind === 'drought' ? 0.018 : 0.012;
    structure.condition = clamp(structure.condition - weathering, 0, 100);
    structure.lit = isLit(state, structure);
  }
}
