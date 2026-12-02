import type {
  Character,
  Good,
  Inventory,
  Profession,
  Structure,
  StructureType,
  TerrainTile,
  WorldState
} from '@genesis/contracts';
import {
  DEFAULT_GOOD_PRICES,
  DEFAULT_POPULATION,
  DEFAULT_SEED,
  DEFAULT_WORLD_SIZE,
  SCHEMA_VERSION,
  TICKS_PER_DAY
} from '@genesis/contracts';
import {
  PRESETS,
  STRUCTURE_DEFINITIONS,
  VILLAGE_NAMES,
  getPreset
} from '@genesis/content';
import type { PresetId } from '@genesis/contracts';
import { Rng } from './rng.js';
import { createCharacter } from './characterFactory.js';
import { emitEvent } from './events.js';
import { clamp, findWalkableNear, isPassable, structureAccessPoint } from './stateUtils.js';

export interface CreateWorldOptions {
  seed?: number;
  width?: number;
  height?: number;
  population?: number;
  preset?: PresetId | string;
}

function generateOctave(rng: Rng, width: number, height: number, cells: number): number[] {
  const gridSize = cells + 1;
  const grid = new Float64Array(gridSize * gridSize);
  for (let i = 0; i < grid.length; i += 1) grid[i] = rng.next();
  const out = new Array<number>(width * height);
  const maxX = Math.max(1, width - 1);
  const maxY = Math.max(1, height - 1);
  for (let y = 0; y < height; y += 1) {
    const gy = (y / maxY) * cells;
    const y0 = Math.min(cells - 0, Math.floor(gy));
    const y1 = Math.min(cells, y0 + 1);
    const fy = gy - y0;
    for (let x = 0; x < width; x += 1) {
      const gx = (x / maxX) * cells;
      const x0 = Math.min(cells, Math.floor(gx));
      const x1 = Math.min(cells, x0 + 1);
      const fx = gx - x0;
      const a = grid[y0 * gridSize + x0];
      const b = grid[y0 * gridSize + x1];
      const c = grid[y1 * gridSize + x0];
      const d = grid[y1 * gridSize + x1];
      const top = a * (1 - fx) + b * fx;
      const bottom = c * (1 - fx) + d * fx;
      out[y * width + x] = top * (1 - fy) + bottom * fy;
    }
  }
  return out;
}

function heightMap(rng: Rng, width: number, height: number): number[] {
  const base = generateOctave(rng, width, height, 5);
  const medium = generateOctave(rng, width, height, 11);
  const detail = generateOctave(rng, width, height, 23);
  const out = new Array<number>(width * height);
  for (let i = 0; i < out.length; i += 1) {
    out[i] = clamp(0.18 + base[i] * 0.55 + medium[i] * 0.2 + detail[i] * 0.1, 0.05, 1);
  }
  return out;
}

function tileIndexFor(width: number, x: number, y: number): number {
  return y * width + x;
}

function buildEmptyState(
  seed: number,
  width: number,
  height: number,
  settlementName: string,
  rngState: number
): WorldState {
  const preset = getPreset('new-beginnings');
  const terrain: TerrainTile[] = [];
  const marketInventory: Inventory = {
    food: preset.startingMarketFood,
    wood: 80,
    stone: 60,
    tools: 12
  };
  const prices = {
    food: Math.max(1, Math.round(DEFAULT_GOOD_PRICES.food * preset.foodPriceMultiplier)),
    wood: DEFAULT_GOOD_PRICES.wood,
    stone: DEFAULT_GOOD_PRICES.stone,
    tools: DEFAULT_GOOD_PRICES.tools
  };
  return {
    schemaVersion: SCHEMA_VERSION,
    settlementName,
    seed,
    rngState,
    revision: 0,
    terrainVersion: 0,
    tick: 8 * 60,
    width,
    height,
    terrain,
    structures: [],
    characters: [],
    market: {
      inventory: marketInventory,
      prices,
      cash: preset.startingMarketCash,
      lastUpdateTick: 8 * 60,
      history: [
        { tick: 8 * 60, foodPrice: prices.food, foodStock: marketInventory.food, cash: preset.startingMarketCash }
      ]
    },
    treasury: {
      money: preset.startingTreasury,
      foodReserve: 0,
      taxesCollected: 0
    },
    weather: { kind: 'clear', untilTick: 8 * 60 + TICKS_PER_DAY, intensity: 0.5 },
    effects: [],
    fires: [],
    prayers: [],
    events: [],
    ledger: { sources: {}, sinks: {} },
    policy: { taxRatePercent: 5, publicFoodReserve: false },
    nextEventId: 1,
    nextCharacterSeq: 1,
    nextStructureSeq: 1,
    nextPrayerSeq: 1,
    nextEffectSeq: 1,
    nextFireSeq: 1,
    nextMemorySeq: 1
  };
}

export function placeStructureAt(
  state: WorldState,
  type: StructureType,
  x: number,
  y: number
): Structure | null {
  const definition = STRUCTURE_DEFINITIONS[type];
  if (x < 0 || y < 0 || x + definition.w > state.width || y + definition.h > state.height) {
    return null;
  }
  for (let dy = 0; dy < definition.h; dy += 1) {
    for (let dx = 0; dx < definition.w; dx += 1) {
      const tile = state.terrain[tileIndexFor(state.width, x + dx, y + dy)];
      if (!tile) return null;
      if (tile.kind === 'water' || tile.kind === 'rock' || tile.kind === 'road') return null;
      if (tile.structureId) return null;
    }
  }
  const structure: Structure = {
    id: `struct_${type}_${state.nextStructureSeq}`,
    type,
    name: definition.label,
    x,
    y,
    w: definition.w,
    h: definition.h,
    ownerId: null,
    condition: 100,
    lit: false,
    builtTick: 0
  };
  state.nextStructureSeq += 1;
  state.structures.push(structure);
  for (let dy = 0; dy < definition.h; dy += 1) {
    for (let dx = 0; dx < definition.w; dx += 1) {
      const index = tileIndexFor(state.width, x + dx, y + dy);
      const tile = state.terrain[index];
      tile.structureId = structure.id;
      if (!definition.passable) {
        tile.passable = false;
      } else {
        tile.kind = 'farm';
        tile.passable = true;
        tile.fertility = Math.max(tile.fertility, 72);
      }
    }
  }
  state.terrainVersion += 1;
  return structure;
}

function findStructureSpot(
  state: WorldState,
  rng: Rng,
  type: StructureType,
  centerX: number,
  centerY: number,
  minRadius: number,
  maxRadius: number
): Structure | null {
  const definition = STRUCTURE_DEFINITIONS[type];
  for (let attempt = 0; attempt < 140; attempt += 1) {
    const angle = rng.next() * Math.PI * 2;
    const radius = rng.int(minRadius, maxRadius);
    const x = Math.round(centerX + Math.cos(angle) * radius - definition.w / 2);
    const y = Math.round(centerY + Math.sin(angle) * radius - definition.h / 2);
    const placed = placeStructureAt(state, type, x, y);
    if (placed) return placed;
  }
  return null;
}

function distribute(total: number, weights: number[]): number[] {
  const counts = new Array<number>(weights.length).fill(0);
  if (total <= 0) return counts;
  if (total < weights.length) {
    const order = weights
      .map((weight, index) => ({ weight, index }))
      .sort((a, b) => b.weight - a.weight || a.index - b.index)
      .slice(0, total);
    for (const entry of order) counts[entry.index] = 1;
    return counts;
  }
  counts.fill(1);
  let remaining = total - weights.length;
  const sumWeights = weights.reduce((sum, weight) => sum + weight, 0);
  const exact = weights.map((weight) => (remaining * weight) / sumWeights);
  const floors = exact.map((value) => Math.floor(value));
  let assigned = 0;
  for (let i = 0; i < counts.length; i += 1) {
    counts[i] += floors[i];
    assigned += floors[i];
  }
  remaining -= assigned;
  const remainders = exact
    .map((value, index) => ({ remainder: value - Math.floor(value), index }))
    .sort((a, b) => b.remainder - a.remainder || a.index - b.index);
  for (let i = 0; i < remaining; i += 1) {
    counts[remainders[i % remainders.length].index] += 1;
  }
  return counts;
}

/** Profession mix for a settlement. Deterministic and population-scaled. */
export function professionMix(population: number): Profession[] {
  const adultProfessions: Profession[] = [
    'farmer',
    'lumberjack',
    'miner',
    'craftsman',
    'merchant',
    'builder',
    'healer',
    'elder'
  ];
  const weights = [28, 12, 7, 10, 8, 6, 3, 4];
  const adults = Math.max(1, Math.min(population, Math.round(population * 0.84)));
  const counts = distribute(adults, weights);
  const professions: Profession[] = [];
  adultProfessions.forEach((profession, index) => {
    for (let i = 0; i < counts[index]; i += 1) professions.push(profession);
  });
  while (professions.length < population) professions.push('child');
  return professions.slice(0, population);
}

function assignWorkplace(
  profession: Profession,
  structures: Structure[],
  load: Map<string, number>
): Structure | null {
  const candidates = structures.filter((structure) => {
    const definition = STRUCTURE_DEFINITIONS[structure.type];
    return definition.workplaces.includes(profession) && (load.get(structure.id) ?? 0) < definition.maxWorkers;
  });
  if (candidates.length === 0) return null;
  candidates.sort((a, b) => (load.get(a.id) ?? 0) - (load.get(b.id) ?? 0) || (a.id < b.id ? -1 : 1));
  const chosen = candidates[0];
  load.set(chosen.id, (load.get(chosen.id) ?? 0) + 1);
  return chosen;
}

function initialLedger(state: WorldState): void {
  const goods: Good[] = ['food', 'wood', 'stone', 'tools'];
  for (const good of goods) {
    let total = state.market.inventory[good] + (good === 'food' ? state.treasury.foodReserve : 0);
    for (const character of state.characters) total += character.inventory[good];
    state.ledger.sources[`world:${good}`] = total;
  }
  let money = state.market.cash + state.treasury.money;
  for (const character of state.characters) money += character.money;
  state.ledger.sources['world:money'] = money;
}

export function createWorld(options: CreateWorldOptions = {}): WorldState {
  const seed = (options.seed ?? DEFAULT_SEED) >>> 0;
  const width = clamp(options.width ?? DEFAULT_WORLD_SIZE, 16, 128);
  const height = clamp(options.height ?? DEFAULT_WORLD_SIZE, 16, 128);
  const population = clamp(options.population ?? DEFAULT_POPULATION, 1, 120);
  const preset = getPreset(options.preset ?? 'new-beginnings');
  const rng = new Rng(seed || 1);
  const village = rng.pick(VILLAGE_NAMES);
  const state = buildEmptyState(seed, width, height, village, rng.state);

  // Adjust starting economy and prices to the chosen preset.
  state.market.inventory.food = preset.startingMarketFood;
  state.market.cash = preset.startingMarketCash;
  state.market.history[0].foodStock = preset.startingMarketFood;
  state.market.history[0].cash = preset.startingMarketCash;
  state.market.prices.food = Math.max(
    1,
    Math.round(DEFAULT_GOOD_PRICES.food * preset.foodPriceMultiplier)
  );
  state.market.history[0].foodPrice = state.market.prices.food;
  state.treasury.money = preset.startingTreasury;

  const heights = heightMap(rng, width, height);
  const centerX = Math.floor(width / 2);
  const centerY = Math.floor(height / 2);

  // Flatten a bowl around the village centre so building lots exist.
  const flatRadius = Math.min(width, height) * 0.24;
  for (let y = 0; y < height; y += 1) {
    for (let x = 0; x < width; x += 1) {
      const index = tileIndexFor(width, x, y);
      const distance = Math.hypot(x - centerX, y - centerY);
      if (distance < flatRadius) {
        const blend = Math.pow(1 - distance / flatRadius, 1.5);
        heights[index] = heights[index] * (1 - blend * 0.9) + 0.45 * blend * 0.9;
      }
    }
  }

  const tiles: TerrainTile[] = new Array(width * height);
  for (let y = 0; y < height; y += 1) {
    for (let x = 0; x < width; x += 1) {
      const index = tileIndexFor(width, x, y);
      tiles[index] = {
        height: heights[index],
        kind: 'grass',
        fertility: clamp(Math.round(45 + heights[index] * 35), 10, 95),
        passable: true,
        structureId: null
      };
    }
  }
  state.terrain = tiles;

  const setWater = (x: number, y: number): void => {
    if (x < 0 || y < 0 || x >= width || y >= height) return;
    const tile = state.terrain[tileIndexFor(width, x, y)];
    tile.kind = 'water';
    tile.passable = false;
    tile.fertility = 0;
    tile.height = 0.14;
  };
  const setSand = (x: number, y: number): void => {
    if (x < 0 || y < 0 || x >= width || y >= height) return;
    const tile = state.terrain[tileIndexFor(width, x, y)];
    if (tile.kind === 'water') return;
    tile.kind = 'sand';
    tile.fertility = clamp(tile.fertility, 10, 30);
    tile.passable = true;
  };
  const setRoad = (x: number, y: number): void => {
    if (x < 0 || y < 0 || x >= width || y >= height) return;
    const tile = state.terrain[tileIndexFor(width, x, y)];
    tile.kind = 'road';
    tile.passable = true;
    tile.fertility = 0;
    tile.height = 0.42;
  };

  // Sinuous river east of the village centre.
  const riverX = (y: number): number =>
    Math.round(centerX + 12 + Math.sin(y / 7) * 3 + Math.sin(y / 3.1) * 1.2);
  for (let y = 0; y < height; y += 1) {
    const rx = riverX(y);
    setWater(rx, y);
    setWater(rx - 1, y);
    if (y % 3 !== 0) setWater(rx + 1, y);
  }
  for (let y = 0; y < height; y += 1) {
    const rx = riverX(y);
    for (const dx of [-2, -1, 0, 1, 2]) setSand(rx + dx, y);
  }

  // A small pond southwest of the square.
  const pondX = centerX - 9;
  const pondY = centerY + 10;
  for (let dy = -3; dy <= 3; dy += 1) {
    for (let dx = -3; dx <= 3; dx += 1) {
      if (dx * dx + dy * dy <= 8) setWater(pondX + dx, pondY + dy);
      else if (dx * dx + dy * dy <= 16) setSand(pondX + dx, pondY + dy);
    }
  }

  // Main roads: one cross through the square plus a bridge over the river.
  for (let x = 0; x < width; x += 1) {
    const index = tileIndexFor(width, x, centerY);
    if (state.terrain[index].kind !== 'water') setRoad(x, centerY);
    else setRoad(x, centerY);
  }
  for (let y = 0; y < height; y += 1) setRoad(centerX, y);
  // A second lane along the northern edge of the settlement.
  for (let x = centerX - 14; x <= centerX + 14; x += 1) {
    if (x >= 0 && x < width) setRoad(x, centerY - 8);
  }

  // Vegetation, rock and sand blending.
  const forestNoise = generateOctave(rng, width, height, 9);
  for (let y = 0; y < height; y += 1) {
    for (let x = 0; x < width; x += 1) {
      const index = tileIndexFor(width, x, y);
      const tile = state.terrain[index];
      if (tile.kind !== 'grass') continue;
      const distance = Math.hypot(x - centerX, y - centerY);
      if (tile.height > 0.79) {
        tile.kind = 'rock';
        tile.passable = false;
        tile.fertility = 0;
      } else if (forestNoise[index] > 0.6 && distance > 11) {
        tile.kind = 'forest';
        tile.fertility = clamp(Math.round(60 + forestNoise[index] * 30), 40, 95);
      }
    }
  }

  // Core buildings near the square.
  placeStructureAt(state, 'shrine', centerX - 1, centerY - 6);
  placeStructureAt(state, 'market', centerX + 5, centerY + 1);
  placeStructureAt(state, 'well', centerX - 4, centerY + 2);
  placeStructureAt(state, 'workshop', centerX - 8, centerY - 5);
  placeStructureAt(state, 'storehouse', centerX + 8, centerY - 6);
  placeStructureAt(state, 'mill', centerX - 10, centerY + 6);
  placeStructureAt(state, 'tavern', centerX + 3, centerY - 10);
  placeStructureAt(state, 'chapel', centerX - 8, centerY - 10);

  const ensure = (type: StructureType, minRadius: number, maxRadius: number): Structure | null => {
    const existing = state.structures.find((structure) => structure.type === type);
    if (existing) return existing;
    return findStructureSpot(state, rng, type, centerX, centerY, minRadius, maxRadius);
  };
  ensure('shrine', 4, 9);
  ensure('market', 4, 9);
  ensure('workshop', 5, 12);
  ensure('storehouse', 5, 12);
  ensure('well', 3, 8);
  ensure('mill', 6, 14);
  ensure('tavern', 5, 12);
  ensure('chapel', 6, 14);

  const farmTarget = Math.max(3, Math.round(population / 8));
  for (let i = 0; i < farmTarget; i += 1) {
    findStructureSpot(state, rng, 'farm', centerX, centerY, 7, 19);
  }
  const houseTarget = Math.max(4, Math.ceil(population / 2.2));
  for (let i = 0; i < houseTarget; i += 1) {
    findStructureSpot(state, rng, 'house', centerX, centerY, 5, 21);
  }
  const extraStructures = preset.extraStructures ?? [];
  for (const extra of extraStructures) {
    for (let i = 0; i < extra.count; i += 1) {
      findStructureSpot(state, rng, extra.type, centerX, centerY, 6, 18);
    }
  }

  // Apply preset fertility to farm tiles.
  if (preset.fertilityMultiplier !== 1) {
    for (const tile of state.terrain) {
      if (tile.kind === 'farm' || tile.kind === 'grass') {
        tile.fertility = clamp(Math.round(tile.fertility * preset.fertilityMultiplier), 5, 100);
      }
    }
  }

  // Inhabitants.
  const professions = professionMix(population);
  const houses = state.structures.filter((structure) => structure.type === 'house');
  const workplaceLoad = new Map<string, number>();
  const startInventory: Inventory = {
    food: preset.startingInventory.food,
    wood: preset.startingInventory.wood,
    stone: preset.startingInventory.stone,
    tools: preset.startingInventory.tools
  };
  professions.forEach((profession, index) => {
    const home = houses.length > 0 ? houses[index % houses.length] : null;
    const workplace = assignWorkplace(profession, state.structures, workplaceLoad);
    const anchor = home
      ? structureAccessPoint(state, home)
      : findWalkableNear(state, { x: centerX, y: centerY }, 12) ?? { x: centerX, y: centerY };
    const pos = findWalkableNear(state, anchor, 6) ?? anchor;
    const character: Character = createCharacter(state, rng, {
      pos,
      profession,
      homeId: home?.id ?? null,
      workplaceId: workplace?.id ?? null,
      traitBias: preset.traitBias,
      moneyRange: [preset.citizenMoneyMin, preset.citizenMoneyMax],
      startingInventory: startInventory
    });
    state.characters.push(character);
    if (home && !home.ownerId) home.ownerId = character.id;
    if (workplace && !workplace.ownerId) workplace.ownerId = character.id;
  });

  // Ensure every character stands on a walkable tile.
  for (const character of state.characters) {
    if (!isPassable(state, character.pos.x, character.pos.y)) {
      const walkable = findWalkableNear(state, character.pos, 20);
      if (walkable) {
        character.pos = walkable;
        character.prevPos = { ...walkable };
      }
    }
  }

  initialLedger(state);
  emitEvent(state, {
    type: 'world:founded',
    message: `${state.settlementName} wakes beneath your gaze with ${state.characters.length} souls.`,
    importance: 5,
    visibility: 'public',
    location: { x: centerX, y: centerY },
    payload: {
      seed,
      preset: preset.id,
      population: state.characters.length
    }
  });
  state.rngState = rng.state;
  return state;
}

/** Exposed for tests: the list of preset ids available. */
export const AVAILABLE_PRESETS = Object.keys(PRESETS) as PresetId[];
