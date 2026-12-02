import type {
  ActionState,
  ActionTypeName,
  Character,
  Goal,
  Position,
  Structure,
  WorldState
} from '@genesis/contracts';
import { TICKS_PER_DAY, TICKS_PER_HOUR } from '@genesis/contracts';
import { STRUCTURE_DEFINITIONS } from '@genesis/content';
import { emitEvent } from './events.js';
import { findNearestTileWhere, findPath } from './pathfinding.js';
import type { Rng } from './rng.js';
import {
  consumeFood,
  marketBuy,
  marketSell,
  produceHourOfWork,
  recordSource
} from './economy.js';
import { shareFood, socialize, treatPatient } from './society.js';
import { prayAction, resolveSuggestion } from './divinity.js';
import {
  clamp,
  findWalkableNear,
  isNight,
  isPassable,
  isWorkTime,
  manhattan,
  structureAccessPoint,
  structureById,
  tileAt
} from './stateUtils.js';

interface Candidate {
  type: ActionTypeName;
  score: number;
  reason: string;
  targetPos: Position | null;
  targetId: string | null;
  structure: Structure | null;
}

const DURATIONS: Partial<Record<ActionTypeName, number>> = {
  eat: 12,
  work: TICKS_PER_HOUR,
  socialize: 20,
  pray: 30,
  gather: 30,
  sell: 5,
  buy: 5,
  repair: TICKS_PER_HOUR * 2,
  seekTreatment: TICKS_PER_HOUR,
  help: 10,
  flee: 15,
  wander: 3,
  idle: 8
};

export function nearestStructure(
  state: WorldState,
  pos: Position,
  type: Structure['type']
): Structure | null {
  const candidates = state.structures.filter((structure) => structure.type === type);
  if (candidates.length === 0) return null;
  candidates.sort((a, b) => {
    const da = Math.abs(a.x + a.w / 2 - pos.x) + Math.abs(a.y + a.h / 2 - pos.y);
    const db = Math.abs(b.x + b.w / 2 - pos.x) + Math.abs(b.y + b.h / 2 - pos.y);
    return da - db || (a.id < b.id ? -1 : 1);
  });
  return candidates[0];
}

function nearestCharacter(
  state: WorldState,
  character: Character,
  predicate: (candidate: Character) => boolean,
  maxDistance = 18
): Character | null {
  let best: Character | null = null;
  let bestDistance = Infinity;
  for (const candidate of state.characters) {
    if (candidate.id === character.id) continue;
    if (!predicate(candidate)) continue;
    const distance = manhattan(candidate.pos, character.pos);
    if (distance < bestDistance && distance <= maxDistance) {
      best = candidate;
      bestDistance = distance;
    }
  }
  return best;
}

function farmWorkPoint(structure: Structure): Position {
  return { x: structure.x + Math.floor(structure.w / 2), y: structure.y + Math.floor(structure.h / 2) };
}

function workTarget(
  state: WorldState,
  character: Character
): { pos: Position; structure: Structure | null; targetId: string | null } | null {
  const profession = character.profession;
  if (profession === 'child') return null;
  const workplace = structureById(state, character.workplaceId);

  if (profession === 'farmer') {
    const farm = workplace?.type === 'farm' ? workplace : nearestStructure(state, character.pos, 'farm');
    if (!farm) return null;
    return { pos: farmWorkPoint(farm), structure: farm, targetId: farm.id };
  }
  if (profession === 'lumberjack') {
    const forest = findNearestTileWhere(
      state,
      character.pos,
      (x, y) => tileAt(state, x, y)?.kind === 'forest',
      24
    );
    return forest ? { pos: forest, structure: null, targetId: null } : null;
  }
  if (profession === 'miner') {
    const spot = findNearestTileWhere(
      state,
      character.pos,
      (x, y) => {
        const neighbours = [
          [1, 0],
          [-1, 0],
          [0, 1],
          [0, -1]
        ];
        return neighbours.some(([dx, dy]) => tileAt(state, x + dx, y + dy)?.kind === 'rock');
      },
      24
    );
    return spot ? { pos: spot, structure: null, targetId: null } : null;
  }
  if (profession === 'builder') {
    const damaged = state.structures
      .filter((structure) => structure.condition < 85)
      .sort((a, b) => a.condition - b.condition || (a.id < b.id ? -1 : 1))[0];
    const target = damaged ?? workplace ?? nearestStructure(state, character.pos, 'storehouse');
    if (!target) return null;
    return { pos: structureAccessPoint(state, target), structure: target, targetId: target.id };
  }

  const expected = STRUCTURE_DEFINITIONS[workplace?.type ?? 'well'].workplaces.includes(profession)
    ? workplace
    : null;
  const fallbackType =
    profession === 'craftsman'
      ? 'workshop'
      : profession === 'merchant'
        ? 'market'
        : profession === 'healer'
          ? 'shrine'
          : profession === 'elder'
            ? 'shrine'
            : null;
  const structure =
    expected ??
    (fallbackType
      ? nearestStructure(state, character.pos, fallbackType) ??
        nearestStructure(state, character.pos, 'chapel')
      : null);
  if (!structure) return null;
  return { pos: structureAccessPoint(state, structure), structure, targetId: structure.id };
}

function planBonus(character: Character, goal: Goal): number {
  if (!character.plan || character.plan.expiresTick <= 0) return 0;
  if (character.plan.goal !== goal) return 0;
  return 22 * character.plan.weight;
}

function surplusOf(character: Character): { good: 'food' | 'wood' | 'stone' | 'tools'; amount: number }[] {
  const result: { good: 'food' | 'wood' | 'stone' | 'tools'; amount: number }[] = [];
  if (character.inventory.food > 8) result.push({ good: 'food', amount: character.inventory.food - 8 });
  if (character.inventory.wood > 10) result.push({ good: 'wood', amount: character.inventory.wood - 10 });
  if (character.inventory.stone > 10) result.push({ good: 'stone', amount: character.inventory.stone - 10 });
  if (character.inventory.tools > 2) result.push({ good: 'tools', amount: character.inventory.tools - 2 });
  return result;
}

function distancePenalty(character: Character, target: Position | null): number {
  if (!target) return 0;
  return manhattan(character.pos, target) * 0.3;
}

function fireNear(state: WorldState, pos: Position, radius: number): boolean {
  return state.fires.some((fire) => Math.abs(fire.x - pos.x) + Math.abs(fire.y - pos.y) <= radius);
}

export function decideForCharacter(state: WorldState, character: Character, rng: Rng): void {
  if (character.pendingSuggestion) {
    const suggestion = character.pendingSuggestion;
    character.pendingSuggestion = null;
    resolveSuggestion(state, character, suggestion.goal, suggestion.mode, rng);
  }

  const market = nearestStructure(state, character.pos, 'market');
  const marketPoint = market ? structureAccessPoint(state, market) : null;
  const shrine = nearestStructure(state, character.pos, 'shrine');
  const shrinePoint = shrine ? structureAccessPoint(state, shrine) : null;
  const home = structureById(state, character.homeId);
  const homePoint = home ? structureAccessPoint(state, home) : character.pos;
  const energy = character.needs.energy;
  const hunger = character.needs.hunger;
  const night = isNight(state.tick);
  const workTime = isWorkTime(state.tick);
  const work = workTarget(state, character);
  const nearbyFriend = nearestCharacter(state, character, () => true, 16);
  const needy = nearestCharacter(state, character, (candidate) => candidate.needs.hunger < 38, 10);
  const healer = nearestCharacter(state, character, (candidate) => candidate.profession === 'healer', 30);
  const damaged = character.profession === 'builder'
    ? state.structures
        .filter((structure) => structure.condition < 85)
        .sort((a, b) => a.condition - b.condition || (a.id < b.id ? -1 : 1))[0] ?? null
    : null;
  const surplus = surplusOf(character);
  const canBuyFood =
    !!market && state.market.inventory.food > 0 && character.money >= state.market.prices.food;
  const canForage = !!findNearestTileWhere(
    state,
    character.pos,
    (x, y) => tileAt(state, x, y)?.kind === 'forest' || tileAt(state, x, y)?.kind === 'grass',
    18
  );
  const hasFood = character.inventory.food > 0;

  const candidates: Candidate[] = [];

  // Survival candidates.
  if (hasFood || canBuyFood) {
    const eatTarget = hasFood
      ? character.pos
      : marketPoint ?? foragePoint(state, character);
    candidates.push({
      type: 'eat',
      score: (100 - hunger) * 1.65 + (hunger < 30 ? 30 : 0) - distancePenalty(character, eatTarget),
      reason: hasFood ? 'Has food in hand' : 'Buys a meal at the market',
      targetPos: eatTarget,
      targetId: null,
      structure: market
    });
  }
  if (!hasFood && canForage) {
    const forage = foragePoint(state, character);
    if (forage) {
      candidates.push({
        type: 'gather',
        score: (100 - hunger) * 0.9 + 6 + (hunger < 30 ? 60 : 0) - distancePenalty(character, forage),
        reason: 'Scavenges the forest edge',
        targetPos: forage,
        targetId: null,
        structure: null
      });
    }
  }

  candidates.push({
    type: 'sleep',
    score:
      (100 - energy) * 1.35 +
      (night ? 55 : 0) +
      (energy < 35 ? 30 : 0) -
      (hunger < 25 ? 80 : 0) -
      distancePenalty(character, homePoint),
    reason: night ? 'Night has fallen' : 'Needs rest',
    targetPos: homePoint,
    targetId: home?.id ?? null,
    structure: home ?? null
  });

  if (work) {
    candidates.push({
      type: 'work',
      score:
        (workTime ? 34 : 4) +
        character.traits.diligence * 0.35 +
        character.traits.ambition * 0.18 +
        planBonus(character, 'work') +
        (100 - character.needs.purpose) * 0.28 -
        (energy < 45 ? 18 : 0) -
        distancePenalty(character, work.pos),
      reason: `Works as a ${character.profession}`,
      targetPos: work.pos,
      targetId: work.targetId,
      structure: work.structure
    });
  }

  if (nearbyFriend) {
    candidates.push({
      type: 'socialize',
      score:
        9 +
        (100 - character.needs.social) * 0.72 +
        character.traits.sociability * 0.28 +
        character.traits.empathy * 0.1 +
        planBonus(character, 'socialize') -
        distancePenalty(character, nearbyFriend.pos),
      reason: `Seeks out ${nearbyFriend.name}`,
      targetPos: nearbyFriend.pos,
      targetId: nearbyFriend.id,
      structure: null
    });
  }

  if (shrinePoint) {
    const openPrayer = state.prayers.some(
      (prayer) => prayer.characterId === character.id && prayer.status === 'open'
    );
    candidates.push({
      type: 'pray',
      score:
        5 +
        (100 - character.needs.purpose) * 0.42 +
        character.divine.belief * 0.32 +
        character.divine.devotion * 0.2 +
        planBonus(character, 'pray') +
        (openPrayer ? 8 : 0) -
        distancePenalty(character, shrinePoint),
      reason: 'Kneels at the shrine',
      targetPos: shrinePoint,
      targetId: shrine?.id ?? null,
      structure: shrine ?? null
    });
  }

  if (market && surplus.length > 0) {
    candidates.push({
      type: 'sell',
      score: 12 + character.traits.greed * 0.08 + planBonus(character, 'trade') - distancePenalty(character, marketPoint),
      reason: 'Sells surplus goods',
      targetPos: marketPoint,
      targetId: market.id,
      structure: market
    });
  }
  if (market && character.inventory.food < 3 && canBuyFood) {
    candidates.push({
      type: 'buy',
      score: 16 + (3 - character.inventory.food) * 4 - distancePenalty(character, marketPoint),
      reason: 'Stocks up on food',
      targetPos: marketPoint,
      targetId: market.id,
      structure: market
    });
  }

  if (needy && character.inventory.food > 1 && character.traits.empathy > 35) {
    candidates.push({
      type: 'help',
      score:
        8 +
        character.traits.empathy * 0.28 +
        planBonus(character, 'share') -
        distancePenalty(character, needy.pos),
      reason: `Shares food with ${needy.name}`,
      targetPos: needy.pos,
      targetId: needy.id,
      structure: null
    });
  }

  if (healer && character.needs.health < 65) {
    const healerWork = structureById(state, healer.workplaceId);
    const healPoint = healerWork ? structureAccessPoint(state, healerWork) : healer.pos;
    candidates.push({
      type: 'seekTreatment',
      score: (100 - character.needs.health) * 0.55 - distancePenalty(character, healPoint),
      reason: `Seeks treatment from ${healer.name}`,
      targetPos: healPoint,
      targetId: healer.id,
      structure: healerWork ?? null
    });
  }

  if (damaged && character.profession === 'builder') {
    candidates.push({
      type: 'repair',
      score: (100 - damaged.condition) * 0.45 + 8 - distancePenalty(character, structureAccessPoint(state, damaged)),
      reason: `Repairs the ${damaged.name.toLowerCase()}`,
      targetPos: structureAccessPoint(state, damaged),
      targetId: damaged.id,
      structure: damaged
    });
  }

  if (character.profession === 'child' || !work) {
    const wander = wanderPoint(state, character, rng);
    if (wander) {
      candidates.push({
        type: 'wander',
        score: 5 + character.traits.curiosity * 0.12 + planBonus(character, 'explore'),
        reason: 'Wanders through the village',
        targetPos: wander,
        targetId: null,
        structure: null
      });
    }
  }

  candidates.push({
    type: 'idle',
    score: 2.5,
    reason: 'Pauses for a moment',
    targetPos: character.pos,
    targetId: null,
    structure: null
  });

  if (fireNear(state, character.pos, 5)) {
    const fleePoint = fleePointFor(state, character);
    candidates.push({
      type: 'flee',
      score: 1000,
      reason: 'Flees from the flames',
      targetPos: fleePoint,
      targetId: null,
      structure: null
    });
  }

  const sorted = candidates
    .filter((candidate) => candidate.score > 0)
    .sort((a, b) => b.score - a.score || a.type.localeCompare(b.type));
  let chosen: Candidate =
    sorted[0] ?? {
      type: 'idle' as ActionTypeName,
      score: 1,
      reason: 'Nothing to do',
      targetPos: character.pos,
      targetId: null,
      structure: null
    };

  // Survival override: a starving person eats or forages before sleeping.
  if (hunger <= 20) {
    const eatCandidate = candidates.find(
      (candidate) => candidate.type === 'eat' && character.inventory.food > 0
    );
    const gatherCandidate = candidates.find((candidate) => candidate.type === 'gather');
    if (eatCandidate) chosen = eatCandidate;
    else if (gatherCandidate) chosen = gatherCandidate;
  }
  if (energy <= 10) {
    const sleepCandidate = candidates.find((candidate) => candidate.type === 'sleep');
    if (sleepCandidate) chosen = sleepCandidate;
  }

  character.lastDecision = {
    chosenType: chosen.type,
    reason: chosen.reason.slice(0, 200),
    score: Math.round(chosen.score * 10) / 10,
    alternatives: sorted.slice(1, 5).map((candidate) => ({
      type: candidate.type,
      score: Math.round(candidate.score * 10) / 10
    }))
  };

  beginAction(state, character, chosen, rng);
}

function foragePoint(state: WorldState, character: Character): Position | null {
  return (
    findNearestTileWhere(
      state,
      character.pos,
      (x, y) => tileAt(state, x, y)?.kind === 'forest',
      20
    ) ??
    findNearestTileWhere(state, character.pos, (x, y) => tileAt(state, x, y)?.kind === 'grass', 16)
  );
}

function wanderPoint(state: WorldState, character: Character, rng: Rng): Position | null {
  for (let attempt = 0; attempt < 24; attempt += 1) {
    const x = character.pos.x + rng.int(-7, 7);
    const y = character.pos.y + rng.int(-7, 7);
    if (isPassable(state, x, y)) return { x, y };
  }
  return findWalkableNear(state, character.pos, 4);
}

function fleePointFor(state: WorldState, character: Character): Position {
  const fire = state.fires
    .map((candidate) => ({
      fire: candidate,
      distance: Math.abs(candidate.x - character.pos.x) + Math.abs(candidate.y - character.pos.y)
    }))
    .sort((a, b) => a.distance - b.distance)[0];
  if (!fire) return character.pos;
  const dx = Math.sign(character.pos.x - fire.fire.x);
  const dy = Math.sign(character.pos.y - fire.fire.y);
  const target = {
    x: clamp(character.pos.x + dx * 8, 0, state.width - 1),
    y: clamp(character.pos.y + dy * 8, 0, state.height - 1)
  };
  return findWalkableNear(state, target, 8) ?? target;
}

function sleepDuration(state: WorldState): number {
  if (isNight(state.tick)) {
    const minutesIntoDay = state.tick % TICKS_PER_DAY;
    const untilMorning = (6 * 60 + TICKS_PER_DAY - minutesIntoDay) % TICKS_PER_DAY;
    return clamp(untilMorning, 60, 8 * 60);
  }
  return 120;
}

function beginAction(
  state: WorldState,
  character: Character,
  candidate: Candidate,
  _rng: Rng
): void {
  const targetPos = candidate.targetPos ?? character.pos;
  const action: ActionState = {
    type: candidate.type,
    phase: 'travel',
    startedTick: state.tick,
    endsTick: 0,
    targetPos: { ...targetPos },
    targetId: candidate.targetId,
    path: [],
    pathIndex: 0,
    reservation: candidate.type === 'work' ? candidate.structure?.id ?? null : null
  };
  character.action = action;
  character.nextDecisionTick = state.tick + 5;

  const duration =
    candidate.type === 'sleep' ? sleepDuration(state) : DURATIONS[candidate.type] ?? 10;

  if (targetPos.x === character.pos.x && targetPos.y === character.pos.y) {
    action.phase = 'acting';
    action.startedTick = state.tick;
    action.endsTick = state.tick + duration;
    return;
  }

  const avoid = new Set<number>(state.fires.map((fire) => fire.y * state.width + fire.x));
  const path = findPath(state, character.pos, targetPos, { avoid });
  if (!path) {
    character.action = null;
    character.nextDecisionTick = state.tick + 6;
    if (candidate.type !== 'idle') {
      character.lastDecision = {
        chosenType: 'idle',
        reason: `Could not reach the ${candidate.type} destination`,
        score: 0,
        alternatives: []
      };
    }
    idleInPlace(state, character);
    return;
  }
  if (path.length === 0) {
    action.phase = 'acting';
    action.startedTick = state.tick;
    action.endsTick = state.tick + duration;
    return;
  }
  action.path = path;
  action.pathIndex = 0;
}

function idleInPlace(state: WorldState, character: Character): void {
  character.action = {
    type: 'idle',
    phase: 'acting',
    startedTick: state.tick,
    endsTick: state.tick + 5,
    targetPos: { ...character.pos },
    targetId: null,
    path: [],
    pathIndex: 0,
    reservation: null
  };
}

export function moveAlongPath(state: WorldState, character: Character): void {
  const action = character.action;
  if (!action || action.phase !== 'travel') return;
  const target = action.targetPos;
  if (action.pathIndex >= action.path.length) {
    arrive(character);
    return;
  }
  const next = action.path[action.pathIndex];
  if (!isPassable(state, next.x, next.y)) {
    if (!target) {
      character.action = null;
      character.nextDecisionTick = state.tick + 2;
      return;
    }
    const avoid = new Set<number>(state.fires.map((fire) => fire.y * state.width + fire.x));
    const path = findPath(state, character.pos, target, { avoid });
    if (!path) {
      character.action = null;
      character.nextDecisionTick = state.tick + 2;
      return;
    }
    action.path = path;
    action.pathIndex = 0;
    return;
  }
  character.prevPos = { ...character.pos };
  character.pos = { ...next };
  if (next.x > character.prevPos.x) character.facing = 'e';
  else if (next.x < character.prevPos.x) character.facing = 'w';
  else if (next.y > character.prevPos.y) character.facing = 's';
  else character.facing = 'n';
  action.pathIndex += 1;
  if (action.pathIndex >= action.path.length) arrive(character);
}

function arrive(character: Character): void {
  const action = character.action;
  if (!action) return;
  action.phase = 'acting';
  action.startedTick = 0;
  action.endsTick = 0;
  action.path = [];
  action.pathIndex = 0;
}

function durationFor(state: WorldState, character: Character): number {
  const action = character.action;
  if (!action) return 0;
  if (action.type === 'sleep') return sleepDuration(state);
  return DURATIONS[action.type] ?? 10;
}

/** Returns true when the character's action completed this tick. */
export function processCharacterTick(state: WorldState, character: Character, rng: Rng): void {
  const action = character.action;

  if (action && action.phase === 'travel') {
    moveAlongPath(state, character);
    return;
  }

  if (action && action.phase === 'acting') {
    if (action.endsTick === 0) {
      action.startedTick = state.tick;
      action.endsTick = state.tick + durationFor(state, character);
    }
    if (action.type === 'sleep' && character.needs.energy >= 96) {
      completeAction(state, character, rng);
      return;
    }
    if (action.type === 'sleep' && !isNight(state.tick) && state.tick - action.startedTick > 30) {
      completeAction(state, character, rng);
      return;
    }
    if (
      action.type !== 'eat' &&
      action.type !== 'sleep' &&
      action.type !== 'flee' &&
      (character.needs.hunger < 4 || character.needs.energy < 3)
    ) {
      character.action = null;
      character.nextDecisionTick = state.tick;
      return;
    }
    if (fireNear(state, character.pos, 3) && action.type !== 'flee' && action.type !== 'pray') {
      character.action = null;
      character.nextDecisionTick = state.tick;
      return;
    }
    if (state.tick >= action.endsTick) {
      completeAction(state, character, rng);
    }
    return;
  }

  if (state.tick >= character.nextDecisionTick) {
    decideForCharacter(state, character, rng);
  }
}

function completeAction(state: WorldState, character: Character, rng: Rng): void {
  const action = character.action;
  if (!action) return;
  const targetPos = action.targetPos;
  const targetId = action.targetId;

  switch (action.type) {
    case 'eat': {
      if (character.inventory.food < 1 && targetPos) {
        const market = nearestStructure(state, character.pos, 'market');
        if (market && manhattan(character.pos, structureAccessPoint(state, market)) <= 1) {
          marketBuy(state, character, 'food', 1);
        }
      }
      if (consumeFood(state, character, 1)) {
        character.needs.hunger = clamp(character.needs.hunger + 42, 0, 100);
        character.needs.happiness = clamp(character.needs.happiness + 2, 0, 100);
      }
      break;
    }
    case 'sleep': {
      character.needs.energy = clamp(character.needs.energy + 8, 0, 100);
      break;
    }
    case 'work': {
      const structure = structureById(state, targetId) ?? null;
      if (character.profession === 'builder') {
        const target = structure ?? nearestStructure(state, character.pos, 'storehouse');
        if (target) {
          target.condition = clamp(target.condition + 18, 0, 100);
          if (character.inventory.wood > 0) {
            character.inventory.wood -= 1;
            state.ledger.sinks['repair:wood'] = (state.ledger.sinks['repair:wood'] ?? 0) + 1;
          }
          character.needs.purpose = clamp(character.needs.purpose + 5, 0, 100);
          if (target.condition >= 100 && rng.chance(0.4)) {
            emitEvent(state, {
              type: 'work:repaired',
              message: `${character.name} finishes repairs on the ${target.name.toLowerCase()}.`,
              participants: [character.id],
              location: character.pos,
              importance: 2,
              visibility: 'public',
              payload: { structureId: target.id }
            });
          }
        }
      } else if (character.profession === 'healer') {
        const patient = nearestCharacter(
          state,
          character,
          (candidate) => candidate.needs.health < 80,
          5
        );
        if (patient) treatPatient(state, character, patient);
        else character.needs.purpose = clamp(character.needs.purpose + 3, 0, 100);
      } else {
        const result = produceHourOfWork(state, character, structure);
        character.needs.purpose = clamp(character.needs.purpose + 4, 0, 100);
        character.needs.happiness = clamp(character.needs.happiness + 1.5, 0, 100);
        if (result.good && result.amount > 0) {
          // Producers offer their surplus at the market. This keeps food
          // circulating for townsfolk who do not farm.
          const reserve = result.good === 'food' ? 12 : 10;
          const surplus = character.inventory[result.good] - reserve;
          if (surplus > 0) {
            marketSell(state, character, result.good, Math.min(surplus, 40));
          }
        }
        if (result.good && result.amount > 0 && rng.chance(0.02)) {
          emitEvent(state, {
            type: 'work:produced',
            message: `${character.name} produces ${result.amount} ${result.good}.`,
            participants: [character.id],
            location: character.pos,
            importance: 1,
            visibility: 'witnessed',
            payload: { good: result.good, amount: result.amount }
          });
        }
        if (character.plan?.goal === 'save' && character.money > 200) {
          character.needs.purpose = clamp(character.needs.purpose + 2, 0, 100);
        }
      }
      break;
    }
    case 'socialize': {
      const other = targetId ? state.characters.find((candidate) => candidate.id === targetId) : null;
      if (other && manhattan(other.pos, character.pos) <= 2) {
        socialize(state, character, other, rng);
      } else {
        character.needs.social = clamp(character.needs.social + 8, 0, 100);
      }
      break;
    }
    case 'pray': {
      prayAction(state, character, rng);
      break;
    }
    case 'gather': {
      character.inventory.food += 2;
      recordSource(state, 'forage:food', 2);
      character.needs.purpose = clamp(character.needs.purpose + 2, 0, 100);
      break;
    }
    case 'sell': {
      const market = nearestStructure(state, character.pos, 'market');
      if (market) {
        let earned = 0;
        for (const surplus of surplusOf(character)) {
          const { earned: value } = marketSell(
            state,
            character,
            surplus.good,
            Math.min(20, surplus.amount)
          );
          earned += value;
        }
        if (earned > 0) character.needs.happiness = clamp(character.needs.happiness + 2, 0, 100);
      }
      break;
    }
    case 'buy': {
      const market = nearestStructure(state, character.pos, 'market');
      if (market) marketBuy(state, character, 'food', 2);
      break;
    }
    case 'repair': {
      const structure = structureById(state, targetId);
      if (structure) {
        structure.condition = clamp(structure.condition + 18, 0, 100);
        character.needs.purpose = clamp(character.needs.purpose + 4, 0, 100);
        if (character.inventory.wood > 0) {
          character.inventory.wood -= 1;
          state.ledger.sinks['repair:wood'] = (state.ledger.sinks['repair:wood'] ?? 0) + 1;
        }
      }
      break;
    }
    case 'seekTreatment': {
      const healer = targetId ? state.characters.find((candidate) => candidate.id === targetId) : null;
      if (healer && manhattan(healer.pos, character.pos) <= 6) {
        treatPatient(state, healer, character);
      } else {
        character.needs.health = clamp(character.needs.health + 5, 0, 100);
      }
      break;
    }
    case 'help': {
      const target = targetId ? state.characters.find((candidate) => candidate.id === targetId) : null;
      if (target && manhattan(target.pos, character.pos) <= 2) {
        if (!shareFood(state, character, target)) {
          character.needs.happiness = clamp(character.needs.happiness - 1, 0, 100);
        }
      }
      break;
    }
    case 'flee': {
      character.needs.safety = clamp(character.needs.safety + 12, 0, 100);
      break;
    }
    case 'wander':
    case 'idle':
    default:
      break;
  }

  character.action = null;
  character.nextDecisionTick = state.tick + 1;
}

export function cancelAction(character: Character): void {
  character.action = null;
}

/** Utility export used by tests to inspect the decision trace. */
export function summarizeDecision(character: Character): string {
  if (!character.lastDecision) return 'no decision yet';
  return `${character.lastDecision.chosenType}: ${character.lastDecision.reason}`;
}
