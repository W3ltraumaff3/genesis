import type {
  Character,
  DivineState,
  Inventory,
  Needs,
  Position,
  Profession,
  Skills,
  Traits,
  Trait,
  WorldState
} from '@genesis/contracts';
import { TICKS_PER_DAY, TRAITS } from '@genesis/contracts';
import {
  FAMILY_NAMES,
  FIRST_NAMES,
  PERSONALITY_ARCHETYPES
} from '@genesis/content';
import type { Rng } from './rng.js';
import { clamp } from './stateUtils.js';

export interface CharacterSeedOptions {
  pos: Position;
  name?: string;
  profession?: Profession;
  age?: number;
  homeId?: string | null;
  workplaceId?: string | null;
  traitBias?: Partial<Record<Trait, number>>;
  moneyRange?: [number, number];
  startingInventory?: Inventory;
}

const PROFESSION_WEIGHTS: Array<[Profession, number]> = [
  ['farmer', 28],
  ['lumberjack', 12],
  ['miner', 7],
  ['craftsman', 10],
  ['merchant', 8],
  ['builder', 6],
  ['healer', 3],
  ['elder', 4],
  ['child', 12]
];

function pickProfession(rng: Rng): Profession {
  const total = PROFESSION_WEIGHTS.reduce((sum, [, weight]) => sum + weight, 0);
  let roll = rng.int(1, total);
  for (const [profession, weight] of PROFESSION_WEIGHTS) {
    roll -= weight;
    if (roll <= 0) return profession;
  }
  return 'farmer';
}

export function uniqueName(state: WorldState, rng: Rng, preferred?: string): string {
  const taken = new Set(state.characters.map((character) => character.name));
  if (preferred && !taken.has(preferred)) return preferred.slice(0, 48);
  for (let attempt = 0; attempt < 60; attempt += 1) {
    const first = rng.pick(FIRST_NAMES);
    const family = rng.pick(FAMILY_NAMES);
    const name = `${first} ${family}`;
    if (!taken.has(name)) return name;
  }
  let suffix = 2;
  const base = preferred ?? `${rng.pick(FIRST_NAMES)} ${rng.pick(FAMILY_NAMES)}`;
  while (taken.has(`${base} ${suffix}`)) suffix += 1;
  return `${base} ${suffix}`;
}

export function createCharacter(
  state: WorldState,
  rng: Rng,
  options: CharacterSeedOptions
): Character {
  const profession = options.profession ?? pickProfession(rng);
  const archetype = rng.pick(PERSONALITY_ARCHETYPES);
  const traits = {} as Traits;
  for (const trait of TRAITS) {
    const base = profession === 'child' ? 45 : 32;
    traits[trait] = clamp(
      Math.round(
        base + rng.int(0, 38) + (archetype[trait] ?? 0) + (options.traitBias?.[trait] ?? 0)
      ),
      5,
      95
    );
  }

  const age =
    options.age ??
    (profession === 'child'
      ? rng.int(5, 14)
      : profession === 'elder'
        ? rng.int(58, 82)
        : rng.int(18, 57));

  const skills: Skills = {
    farming: clamp(
      Math.round((profession === 'farmer' ? 55 : 12) + rng.int(0, 28) + traits.diligence / 5),
      5,
      95
    ),
    crafting: clamp(
      Math.round((profession === 'craftsman' ? 55 : 12) + rng.int(0, 28) + traits.curiosity / 5),
      5,
      95
    ),
    trading: clamp(
      Math.round((profession === 'merchant' ? 55 : 12) + rng.int(0, 28) + traits.greed / 5),
      5,
      95
    ),
    leadership: clamp(
      Math.round((profession === 'elder' ? 55 : 12) + rng.int(0, 28) + traits.ambition / 5),
      5,
      95
    )
  };

  const needs: Needs =
    profession === 'child'
      ? {
          hunger: rng.int(75, 95),
          energy: rng.int(80, 100),
          health: rng.int(80, 100),
          safety: rng.int(70, 95),
          happiness: rng.int(60, 90),
          social: rng.int(55, 85),
          purpose: rng.int(55, 85)
        }
      : {
          hunger: rng.int(62, 88),
          energy: rng.int(65, 92),
          health: rng.int(68, 98),
          safety: rng.int(62, 92),
          happiness: rng.int(50, 85),
          social: rng.int(45, 80),
          purpose: rng.int(45, 80)
        };

  const moneyRange = options.moneyRange ?? [20, 60];
  const [moneyMin, moneyMax] = moneyRange;
  const inventory: Inventory = options.startingInventory
    ? { ...options.startingInventory }
    : { food: 2, wood: 0, stone: 0, tools: 0 };

  const divine: DivineState = {
    belief: rng.int(20, 60),
    devotion: rng.int(10, 40),
    gratitude: rng.int(15, 30),
    fear: rng.int(8, 25),
    benevolence: rng.int(45, 65),
    reliability: rng.int(35, 55)
  };

  const seq = state.nextCharacterSeq;
  state.nextCharacterSeq += 1;

  return {
    id: `char_${String(seq).padStart(4, '0')}`,
    name: uniqueName(state, rng, options.name),
    age,
    profession,
    appearanceSeed: rng.int(0, 999_999),
    pos: { ...options.pos },
    prevPos: { ...options.pos },
    facing: 's',
    homeId: options.homeId ?? null,
    workplaceId: options.workplaceId ?? null,
    traits,
    needs,
    skills,
    inventory,
    money: rng.int(moneyMin, moneyMax),
    action: null,
    nextDecisionTick: state.tick + rng.int(0, 15),
    relationships: {},
    divine,
    memories: [],
    plan: {
      goal: profession === 'merchant' ? 'trade' : profession === 'child' ? 'explore' : 'work',
      weight: 0.5,
      createdTick: state.tick,
      expiresTick: state.tick + 5 * TICKS_PER_DAY,
      source: 'procedural'
    },
    lastDecision: null,
    pendingSuggestion: null
  };
}
