import type { WorldState } from '@genesis/contracts';
import { TICKS_PER_DAY, TICKS_PER_HOUR } from '@genesis/contracts';
import { processCharacterTick } from './actions.js';
import { prayerTick } from './divinity.js';
import { dailyEconomyTick } from './economy.js';
import { environmentTick } from './environment.js';
import { assertInvariants } from './invariants.js';
import { computeMetrics, type WorldMetrics } from './metrics.js';
import { needsTick, structureWearTick } from './needs.js';
import { Rng } from './rng.js';
import { societyDailyTick } from './society.js';
import { sortedCharacters } from './stateUtils.js';
import { createWorld, type CreateWorldOptions } from './worldgen.js';

export interface StepOptions {
  /** Run full invariant checks after the tick (slow; tests and debugging). */
  strict?: boolean;
}

/**
 * Advance the authoritative simulation by exactly one simulated minute.
 *
 * Order: time -> environment -> needs -> character actions/movement ->
 * economy -> society -> prayers. No wall clock, network or rendering code is
 * touched here.
 */
export function stepWorld(state: WorldState, options: StepOptions = {}): void {
  const rng = new Rng(state.rngState);
  state.tick += 1;

  environmentTick(state, rng);

  if (state.tick % 10 === 0) {
    needsTick(state);
    structureWearTick(state);
  }

  for (const character of sortedCharacters(state)) {
    processCharacterTick(state, character, rng);
  }

  dailyEconomyTick(state);

  if (state.tick % TICKS_PER_DAY === 0) {
    societyDailyTick(state);
  }
  if (state.tick % TICKS_PER_HOUR === 0) {
    prayerTick(state, rng);
  }

  state.rngState = rng.state;

  if (options.strict) {
    assertInvariants(state);
  }
}

export function advanceWorld(state: WorldState, ticks: number, options: StepOptions = {}): void {
  for (let i = 0; i < ticks; i += 1) stepWorld(state, options);
}

export function worldTime(state: WorldState): {
  day: number;
  hour: number;
  minute: number;
  label: string;
  isNight: boolean;
} {
  const day = Math.floor(state.tick / TICKS_PER_DAY) + 1;
  const minutes = state.tick % TICKS_PER_DAY;
  const hour = Math.floor(minutes / 60);
  const minute = minutes % 60;
  const isNight = hour >= 22 || hour < 6;
  return {
    day,
    hour,
    minute,
    label: `Day ${day} · ${String(hour).padStart(2, '0')}:${String(minute).padStart(2, '0')}`,
    isNight
  };
}

export interface HeadlessOptions extends CreateWorldOptions {
  days: number;
  strict?: boolean;
  onDay?: (metrics: WorldMetrics, state: WorldState) => void;
}

export interface HeadlessResult {
  state: WorldState;
  metrics: WorldMetrics[];
  elapsedMs: number;
}

/** Run the game without rendering or inference. Used by QA and the CLI. */
export function runHeadless(options: HeadlessOptions): HeadlessResult {
  const startedAt = performance.now();
  const state = createWorld(options);
  const results: WorldMetrics[] = [];
  const days = Math.max(0, Math.floor(options.days));
  for (let day = 0; day < days; day += 1) {
    for (let minute = 0; minute < TICKS_PER_DAY; minute += 1) {
      stepWorld(state, { strict: options.strict });
    }
    const metrics = computeMetrics(state);
    results.push(metrics);
    options.onDay?.(metrics, state);
  }
  if (options.strict) assertInvariants(state);
  return { state, metrics: results, elapsedMs: performance.now() - startedAt };
}

export { createWorld };
