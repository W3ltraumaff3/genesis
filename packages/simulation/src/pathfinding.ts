import type { Position, WorldState } from '@genesis/contracts';
import { MinHeap } from './heap.js';
import { isPassable, tileAt } from './stateUtils.js';

const NEIGHBORS: ReadonlyArray<Position> = [
  { x: 0, y: -1 },
  { x: 1, y: 0 },
  { x: 0, y: 1 },
  { x: -1, y: 0 }
];

export interface PathOptions {
  maxExpansions?: number;
  /** Tile indices that should be avoided (fire, danger). */
  avoid?: ReadonlySet<number>;
}

/**
 * A* over the logical tile grid. Deterministic neighbour order and tie-breaks
 * make identical states produce identical paths. Returns the path excluding
 * the start tile, or null when unreachable.
 */
export function findPath(
  state: WorldState,
  start: Position,
  goal: Position,
  options: PathOptions = {}
): Position[] | null {
  if (!isPassable(state, start.x, start.y) || !isPassable(state, goal.x, goal.y)) {
    return null;
  }
  if (start.x === goal.x && start.y === goal.y) return [];

  const width = state.width;
  const height = state.height;
  const total = width * height;
  const startIndex = start.y * width + start.x;
  const goalIndex = goal.y * width + goal.x;
  const gScore = new Int32Array(total).fill(-1);
  const cameFrom = new Int32Array(total).fill(-1);
  const closed = new Uint8Array(total);
  const heap = new MinHeap();
  const maxExpansions = options.maxExpansions ?? 6000;
  const avoid = options.avoid;

  const heuristic = (index: number): number => {
    const x = index % width;
    const y = Math.floor(index / width);
    return (Math.abs(x - goal.x) + Math.abs(y - goal.y)) * 3;
  };

  gScore[startIndex] = 0;
  heap.push(heuristic(startIndex), heuristic(startIndex), startIndex);
  let expansions = 0;

  while (heap.size > 0 && expansions < maxExpansions) {
    const entry = heap.pop();
    if (!entry) break;
    const current = entry.value;
    if (closed[current]) continue;
    closed[current] = 1;
    expansions += 1;
    if (current === goalIndex) {
      const path: Position[] = [];
      let cursor = current;
      while (cursor !== startIndex && cursor !== -1) {
        path.push({ x: cursor % width, y: Math.floor(cursor / width) });
        cursor = cameFrom[cursor];
      }
      path.reverse();
      return path;
    }

    const cx = current % width;
    const cy = Math.floor(current / width);
    for (const offset of NEIGHBORS) {
      const nx = cx + offset.x;
      const ny = cy + offset.y;
      if (nx < 0 || ny < 0 || nx >= width || ny >= height) continue;
      const neighbor = ny * width + nx;
      if (closed[neighbor]) continue;
      if (avoid?.has(neighbor)) continue;
      const tile = tileAt(state, nx, ny);
      if (!tile || !tile.passable) continue;
      const stepCost = tile.kind === 'road' ? 3 : 4;
      const tentative = gScore[current] + stepCost;
      if (gScore[neighbor] === -1 || tentative < gScore[neighbor]) {
        gScore[neighbor] = tentative;
        cameFrom[neighbor] = current;
        const priority = tentative + heuristic(neighbor);
        heap.push(priority, heuristic(neighbor), neighbor);
      }
    }
  }
  return null;
}

/** Find the nearest passable tile matching a predicate, scanning rings outward. */
export function findNearestTileWhere(
  state: WorldState,
  start: Position,
  predicate: (x: number, y: number, index: number) => boolean,
  maxRadius = 24
): Position | null {
  for (let radius = 0; radius <= maxRadius; radius += 1) {
    const candidates: Position[] = [];
    for (let dy = -radius; dy <= radius; dy += 1) {
      for (let dx = -radius; dx <= radius; dx += 1) {
        if (Math.abs(dx) !== radius && Math.abs(dy) !== radius) continue;
        const x = start.x + dx;
        const y = start.y + dy;
        if (x < 0 || y < 0 || x >= state.width || y >= state.height) continue;
        if (!isPassable(state, x, y)) continue;
        if (predicate(x, y, y * state.width + x)) candidates.push({ x, y });
      }
    }
    if (candidates.length > 0) {
      candidates.sort(
        (a, b) =>
          Math.abs(a.x - start.x) +
            Math.abs(a.y - start.y) -
            (Math.abs(b.x - start.x) + Math.abs(b.y - start.y)) || a.y - b.y || a.x - b.x
      );
      return candidates[0];
    }
  }
  return null;
}
