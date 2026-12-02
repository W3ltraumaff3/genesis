import type { Character, Position, Structure, TerrainTile, WorldState } from '@genesis/contracts';
import { TICKS_PER_DAY, TICKS_PER_HOUR, tileIndex } from '@genesis/contracts';

export function clamp(value: number, min: number, max: number): number {
  return value < min ? min : value > max ? max : value;
}

export function tileAt(state: WorldState, x: number, y: number): TerrainTile | undefined {
  if (x < 0 || y < 0 || x >= state.width || y >= state.height) return undefined;
  return state.terrain[y * state.width + x];
}

export function tileAtPos(state: WorldState, pos: Position): TerrainTile | undefined {
  return tileAt(state, pos.x, pos.y);
}

export function setTile(state: WorldState, x: number, y: number, tile: TerrainTile): void {
  if (x < 0 || y < 0 || x >= state.width || y >= state.height) return;
  state.terrain[y * state.width + x] = tile;
}

export function indexOf(state: WorldState, pos: Position): number {
  return tileIndex(state.width, pos.x, pos.y);
}

export function characterById(state: WorldState, id: string): Character | undefined {
  return state.characters.find((character) => character.id === id);
}

export function structureById(state: WorldState, id: string | null): Structure | undefined {
  if (!id) return undefined;
  return state.structures.find((structure) => structure.id === id);
}

export function sortedCharacters(state: WorldState): Character[] {
  return [...state.characters].sort((a, b) => (a.id < b.id ? -1 : a.id > b.id ? 1 : 0));
}

export function sortedStructures(state: WorldState): Structure[] {
  return [...state.structures].sort((a, b) => (a.id < b.id ? -1 : a.id > b.id ? 1 : 0));
}

export function hourOfTick(tick: number): number {
  return Math.floor((tick % TICKS_PER_DAY) / TICKS_PER_HOUR);
}

export function minuteOfDay(tick: number): number {
  return tick % TICKS_PER_DAY;
}

export function dayOfTick(tick: number): number {
  return Math.floor(tick / TICKS_PER_DAY);
}

export function isNight(tick: number): boolean {
  const hour = hourOfTick(tick);
  return hour >= 22 || hour < 6;
}

export function isWorkTime(tick: number): boolean {
  const hour = hourOfTick(tick);
  return hour >= 7 && hour < 18;
}

export function manhattan(a: Position, b: Position): number {
  return Math.abs(a.x - b.x) + Math.abs(a.y - b.y);
}

export function euclideanSquared(a: Position, b: Position): number {
  const dx = a.x - b.x;
  const dy = a.y - b.y;
  return dx * dx + dy * dy;
}

export function isPassable(state: WorldState, x: number, y: number): boolean {
  const tile = tileAt(state, x, y);
  return !!tile && tile.passable;
}

export function isOccupied(state: WorldState, x: number, y: number): boolean {
  return !!tileAt(state, x, y)?.structureId;
}

/** Breadth-first search for the nearest passable tile around `pos`. */
export function findWalkableNear(
  state: WorldState,
  pos: Position,
  maxRadius = 10
): Position | null {
  if (isPassable(state, pos.x, pos.y)) return { x: pos.x, y: pos.y };
  for (let radius = 1; radius <= maxRadius; radius += 1) {
    for (let dy = -radius; dy <= radius; dy += 1) {
      for (let dx = -radius; dx <= radius; dx += 1) {
        if (Math.abs(dx) !== radius && Math.abs(dy) !== radius) continue;
        const x = pos.x + dx;
        const y = pos.y + dy;
        if (isPassable(state, x, y)) return { x, y };
      }
    }
  }
  return null;
}

/** Deterministic walkable access tile for a building footprint. */
export function structureAccessPoint(state: WorldState, structure: Structure): Position {
  const candidates: Position[] = [];
  for (let x = structure.x; x < structure.x + structure.w; x += 1) {
    candidates.push({ x, y: structure.y + structure.h });
    candidates.push({ x, y: structure.y - 1 });
  }
  for (let y = structure.y; y < structure.y + structure.h; y += 1) {
    candidates.push({ x: structure.x - 1, y });
    candidates.push({ x: structure.x + structure.w, y });
  }
  candidates.sort((a, b) => {
    const da = Math.abs(a.x - (structure.x + structure.w / 2)) + Math.abs(a.y - (structure.y + structure.h));
    const db = Math.abs(b.x - (structure.x + structure.w / 2)) + Math.abs(b.y - (structure.y + structure.h));
    return da - db || a.y - b.y || a.x - b.x;
  });
  for (const candidate of candidates) {
    if (isPassable(state, candidate.x, candidate.y)) return candidate;
  }
  return findWalkableNear(state, { x: structure.x, y: structure.y }, 12) ?? {
    x: structure.x,
    y: structure.y
  };
}

export function countStructures(state: WorldState, type: Structure['type']): number {
  return state.structures.filter((structure) => structure.type === type).length;
}

export function totalMoneyInWorld(state: WorldState): number {
  return (
    state.market.cash +
    state.treasury.money +
    state.characters.reduce((sum, character) => sum + character.money, 0)
  );
}

export function totalGoodsInWorld(state: WorldState, good: keyof Character['inventory']): number {
  const citizenGoods = state.characters.reduce(
    (sum, character) => sum + character.inventory[good],
    0
  );
  return citizenGoods + state.market.inventory[good] + (good === 'food' ? state.treasury.foodReserve : 0);
}
